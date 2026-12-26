// Command load measures the real API under the load of a small evening peak.
//
// It creates its own database on this computer, fills it, starts the API binary
// it is given against that database, imitates phones, and removes everything
// again. Firebase and LiveKit are replaced by stubs inside the process. It has
// no option to load an API that is already running, by design. Do not run it
// through a tunnel or beside a database that people use: "this computer" is all
// it can check. Run it with
// `make load-baseline`; docs/engineering/audits/LOAD-BASELINE-2026-12-25.md
// explains the results.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
)

func main() {
	if err := execute(); err != nil {
		fmt.Fprintln(os.Stderr, "load:", err)
		os.Exit(1)
	}
}

func execute() (err error) {
	profileName := flag.String("profile", "trial", "trial, launch, or growth")
	binary := flag.String("api", "", "path of the API binary to start")
	migrations := flag.String("migrations", "migrations", "folder of the migrations")
	circles := flag.Int("circles", 100, "circles in the database, most of them only data")
	pool := flag.Int("pool", 4, "database connections of the API; 4 is its default on a server with 2 processors")
	procs := flag.Int("procs", 2, "processors the API may use")
	outage := flag.Duration("outage", 0, "extra time the server stays down in the restart")
	together := flag.Bool("together", false, "all teachers act in the same instant instead of spread over 6 seconds")
	flag.Parse()

	admin, err := parseLocalAdminURL(os.Getenv("LOAD_ADMIN_DATABASE_URL"))
	if err != nil {
		return err
	}
	var chosen profile
	for _, p := range profiles {
		if p.name == *profileName {
			chosen = p
		}
	}
	if chosen.name == "" || *binary == "" || *circles < chosen.circles {
		return errors.New("give -api, a known -profile, and at least as many -circles as the profile uses")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	adminDB, err := pgx.ConnectConfig(ctx, admin)
	if err != nil {
		return errors.New("cannot reach the local PostgreSQL")
	}
	defer func() { _ = adminDB.Close(context.Background()) }()
	name := databasePrefix + strconv.FormatInt(time.Now().UnixNano(), 36)
	if _, err := adminDB.Exec(context.Background(), "CREATE DATABASE "+pgx.Identifier{name}.Sanitize()); err != nil {
		return fmt.Errorf("create database: %w", err)
	}
	defer func() {
		_, dropErr := adminDB.Exec(context.Background(), "DROP DATABASE "+pgx.Identifier{name}.Sanitize()+" WITH (FORCE)")
		err = errors.Join(err, dropErr)
	}()

	config := admin.Copy()
	config.Database = name
	db, err := pgx.ConnectConfig(ctx, config)
	if err != nil {
		return fmt.Errorf("open load database: %w", err)
	}
	defer func() { _ = db.Close(context.Background()) }()
	seeding := time.Now()
	if err := migrate(ctx, db, *migrations); err != nil {
		return err
	}
	if err := seed(ctx, db, chosen, *circles); err != nil {
		return err
	}
	fmt.Printf("## Profile %s: %d live circles of 1 teacher and %d students\n\n", chosen.name, chosen.circles, chosen.students)
	fmt.Printf("API: %d processors, %d database connections. Seeded in %s.\n", *procs, *pool, time.Since(seeding).Round(time.Second))
	if err := writeSize(ctx, os.Stdout, db); err != nil {
		return err
	}

	// The tables below must count the load only, not the seeding.
	if _, err := db.Exec(ctx, "SELECT pg_stat_reset()"); err != nil {
		return fmt.Errorf("reset statistics: %w", err)
	}

	workDir, err := os.MkdirTemp("", "halaqaty-load-")
	if err != nil {
		return fmt.Errorf("create work folder: %w", err)
	}
	defer func() { _ = os.RemoveAll(workDir) }()
	stub, err := startStubs()
	if err != nil {
		return err
	}
	defer func() { _ = stub.server.Close() }()
	databaseURL := url.URL{Scheme: "postgres", User: url.UserPassword(admin.User, admin.Password),
		Host: net.JoinHostPort(admin.Host, strconv.Itoa(int(admin.Port))), Path: name,
		RawQuery: "sslmode=disable&pool_max_conns=" + strconv.Itoa(*pool)}
	api, err := newAPIServer(*binary, databaseURL.String(), workDir, stub, *procs)
	if err != nil {
		return err
	}
	if err := api.start(ctx); err != nil {
		return err
	}
	defer api.stop()

	watch := &databaseWatch{queries: map[string]int{}}
	watchCtx, stopWatch := context.WithCancel(ctx)
	watched := make(chan struct{})
	watchDB, err := pgx.ConnectConfig(ctx, config)
	if err != nil {
		stopWatch()
		return fmt.Errorf("open watch connection: %w", err)
	}
	go func() { defer close(watched); watch.run(watchCtx, watchDB) }()

	record := newRecorder()
	r := newRun(chosen, api, stub, record)
	r.together = *together
	runErr := r.evening(ctx, *outage)
	stopWatch()
	<-watched
	_ = watchDB.Close(context.Background())
	if runErr == nil {
		runErr = r.sharedAddress(ctx, db)
	}
	record.write(os.Stdout)
	fmt.Printf("\nAt the end of the live phase: %d open WebSockets, API memory %.0f MiB, API processor time so far %.1f s.\n", r.liveSockets, r.liveMemory, r.liveCPU)
	return errors.Join(runErr, watch.write(ctx, os.Stdout, db), copyAPIErrors(os.Stdout, api.logPath))
}

func writeSize(ctx context.Context, out io.Writer, db *pgx.Conn) error {
	rows, err := db.Query(ctx, `SELECT relname, reltuples::bigint FROM pg_class
		WHERE relkind = 'r' AND relnamespace = 'public'::regnamespace AND reltuples >= 1000 ORDER BY reltuples DESC`)
	if err != nil {
		return fmt.Errorf("read data size: %w", err)
	}
	defer rows.Close()
	_, _ = fmt.Fprint(out, "\nRows: ")
	for rows.Next() {
		var table string
		var count int64
		if err := rows.Scan(&table, &count); err != nil {
			return fmt.Errorf("scan data size: %w", err)
		}
		_, _ = fmt.Fprintf(out, "%s %d; ", table, count)
	}
	_, _ = fmt.Fprintln(out)
	return rows.Err()
}
