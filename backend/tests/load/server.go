package main

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"google.golang.org/protobuf/encoding/protowire"
)

const (
	apiAddress      = "127.0.0.1:8080" // the API always listens on port 8080
	firebaseProject = "demo-halaqaty-load"
	// deadProxy accepts nothing, so a call to any outside HTTPS service fails
	// inside this computer.
	deadProxy = "http://127.0.0.1:9"
)

// stubs stands in for Firebase and the LiveKit room service on the loopback
// address. No request leaves the computer.
type stubs struct {
	address string
	server  *http.Server

	mu    sync.Mutex
	rooms map[string]map[string]struct{}
}

func startStubs() (*stubs, error) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, fmt.Errorf("listen for stubs: %w", err)
	}
	s := &stubs{address: listener.Addr().String(), rooms: map[string]map[string]struct{}{}}
	mux := http.NewServeMux()
	mux.HandleFunc("/identitytoolkit.googleapis.com/", s.lookupAccount)
	mux.HandleFunc("/twirp/livekit.RoomService/ListParticipants", s.listParticipants)
	mux.HandleFunc("/twirp/livekit.RoomService/", func(w http.ResponseWriter, _ *http.Request) {
		// An empty protobuf message is a valid answer to the other room calls.
		w.Header().Set("Content-Type", "application/protobuf")
	})
	s.server = &http.Server{Handler: mux, ReadHeaderTimeout: 5 * time.Second}
	go func() { _ = s.server.Serve(listener) }()
	return s, nil
}

// lookupAccount answers the revocation check of sign-in for any account.
func (s *stubs) lookupAccount(w http.ResponseWriter, r *http.Request) {
	var request struct {
		LocalID []string `json:"localId"`
	}
	if err := json.NewDecoder(r.Body).Decode(&request); err != nil || len(request.LocalID) != 1 {
		http.Error(w, "unsupported", http.StatusBadRequest)
		return
	}
	uid := request.LocalID[0]
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]any{"users": []map[string]any{{
		"localId": uid, "email": uid + "@example.test", "validSince": "1",
	}}})
}

// connect records that a person reached the media room, as LiveKit would.
func (s *stubs) connect(room, identity string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.rooms[room] == nil {
		s.rooms[room] = map[string]struct{}{}
	}
	s.rooms[room][identity] = struct{}{}
}

// listParticipants answers with ListParticipantsResponse{participants: 1},
// each ParticipantInfo{identity: 2}. It is written by hand because only
// internal/sessions/livekit may import the provider SDK (ADR-015).
func (s *stubs) listParticipants(w http.ResponseWriter, r *http.Request) {
	body, err := io.ReadAll(r.Body)
	if err != nil {
		http.Error(w, "unreadable", http.StatusBadRequest)
		return
	}
	var room string
	if _, _, n := protowire.ConsumeTag(body); n > 0 {
		raw, _ := protowire.ConsumeBytes(body[n:])
		room = string(raw)
	}
	var out []byte
	s.mu.Lock()
	for identity := range s.rooms[room] {
		participant := protowire.AppendString(protowire.AppendTag(nil, 2, protowire.BytesType), identity)
		out = protowire.AppendBytes(protowire.AppendTag(out, 1, protowire.BytesType), participant)
	}
	s.mu.Unlock()
	w.Header().Set("Content-Type", "application/protobuf")
	_, _ = w.Write(out)
}

// apiServer runs the production API binary as a child process.
type apiServer struct {
	binary      string
	databaseURL string
	stubAddress string
	credentials string
	roomKey     string
	procs       int
	logPath     string
	command     *exec.Cmd
}

func newAPIServer(binary, databaseURL, workDir string, stub *stubs, procs int) (*apiServer, error) {
	credentials, err := writeDummyCredentials(workDir, stub.address)
	if err != nil {
		return nil, err
	}
	key := make([]byte, 32)
	if _, err := rand.Read(key); err != nil {
		return nil, fmt.Errorf("generate room key: %w", err)
	}
	return &apiServer{
		binary: binary, databaseURL: databaseURL, stubAddress: stub.address, credentials: credentials,
		roomKey: base64.StdEncoding.EncodeToString(key), procs: procs, logPath: filepath.Join(workDir, "api.log"),
	}, nil
}

// start launches the API and waits for its health check. The environment is
// written out in full, so no real key or address of the caller's shell reaches
// the server. Rate limits keep their production defaults; one trusted proxy
// lets each simulated phone have its own address, as behind the real proxy.
func (a *apiServer) start(ctx context.Context) error {
	if connection, err := net.DialTimeout("tcp", apiAddress, time.Second); err == nil {
		_ = connection.Close()
		return errors.New("port 8080 is in use; refusing to send load to a server this tool did not start")
	}
	log, err := os.OpenFile(a.logPath, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return fmt.Errorf("open API log: %w", err)
	}
	defer func() { _ = log.Close() }()
	a.command = exec.Command(a.binary)
	a.command.Stdout, a.command.Stderr = log, log
	a.command.Env = []string{
		"PATH=" + os.Getenv("PATH"),
		"DATABASE_URL=" + a.databaseURL,
		"GOMAXPROCS=" + strconv.Itoa(a.procs),
		"FIREBASE_PROJECT_ID=" + firebaseProject,
		"FIREBASE_AUTH_EMULATOR_HOST=" + a.stubAddress,
		"GOOGLE_APPLICATION_CREDENTIALS=" + a.credentials,
		"HTTPS_PROXY=" + deadProxy,
		"LIVEKIT_ENDPOINT=http://" + a.stubAddress,
		"LIVEKIT_API_KEY=load", "LIVEKIT_API_SECRET=load-test-only-secret-0123456789abcdef",
		"SESSION_MEDIA_ROOM_HMAC_KEY=" + a.roomKey,
		"AUTH_TRUSTED_PROXY_COUNT=1",
	}
	if err := a.command.Start(); err != nil {
		return fmt.Errorf("start API: %w", err)
	}
	deadline := time.Now().Add(30 * time.Second)
	for time.Now().Before(deadline) {
		request, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+apiAddress+"/health", nil)
		if err != nil {
			return fmt.Errorf("build health request: %w", err)
		}
		if response, err := http.DefaultClient.Do(request); err == nil {
			_ = response.Body.Close()
			if response.StatusCode == http.StatusOK {
				return nil
			}
		}
		if ctx.Err() != nil {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	a.stop()
	tail, _ := os.ReadFile(a.logPath)
	return fmt.Errorf("the API did not become healthy; the end of its log:\n%s", tail[max(0, len(tail)-2000):])
}

// stop ends only the process this tool started.
func (a *apiServer) stop() {
	if a.command == nil || a.command.Process == nil {
		return
	}
	_ = a.command.Process.Signal(syscall.SIGTERM)
	done := make(chan struct{})
	go func() { _ = a.command.Wait(); close(done) }()
	select {
	case <-done:
	case <-time.After(12 * time.Second):
		_ = a.command.Process.Kill()
		<-done
	}
	a.command = nil
}

// usage returns the CPU seconds used so far and the resident memory in MiB.
// It reads /proc, so it reports zeros where that does not exist.
func (a *apiServer) usage() (cpuSeconds, memoryMiB float64) {
	if a.command == nil || a.command.Process == nil {
		return 0, 0
	}
	raw, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", a.command.Process.Pid))
	if err != nil {
		return 0, 0
	}
	_, after, _ := strings.Cut(string(raw), ") ")
	fields := strings.Fields(after)
	if len(fields) < 22 {
		return 0, 0
	}
	// Fields 14, 15 and 24 of proc(5): user and system time in 1/100 s, and
	// resident pages of 4 KiB. The first two fields were cut off above.
	user, _ := strconv.ParseFloat(fields[11], 64)
	system, _ := strconv.ParseFloat(fields[12], 64)
	pages, _ := strconv.ParseFloat(fields[21], 64)
	return (user + system) / 100, pages * 4 / 1024
}

// writeDummyCredentials creates a service account that no Google service
// knows. The API needs one to build its push client. Nobody in the seeded data
// has a device, so no push is ever attempted.
func writeDummyCredentials(dir, stubAddress string) (string, error) {
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		return "", fmt.Errorf("generate dummy key: %w", err)
	}
	encoded, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		return "", fmt.Errorf("encode dummy key: %w", err)
	}
	content, err := json.Marshal(map[string]string{
		"type": "service_account", "project_id": firebaseProject, "private_key_id": "load",
		"private_key":  string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: encoded})),
		"client_email": "load@example.test", "client_id": "1",
		"token_uri": "http://" + stubAddress + "/refused",
	})
	if err != nil {
		return "", fmt.Errorf("encode dummy credentials: %w", err)
	}
	path := filepath.Join(dir, "dummy-service-account.json")
	if err := os.WriteFile(path, content, 0o600); err != nil {
		return "", fmt.Errorf("write dummy credentials: %w", err)
	}
	return path, nil
}

// unsignedToken builds the kind of ID token the Firebase SDK accepts only when
// it is pointed at an emulator.
func unsignedToken(uid string, now time.Time) string {
	encode := func(v any) string {
		raw, _ := json.Marshal(v)
		return base64.RawURLEncoding.EncodeToString(raw)
	}
	return encode(map[string]string{"alg": "none", "typ": "JWT"}) + "." + encode(map[string]any{
		"iss": "https://securetoken.google.com/" + firebaseProject, "aud": firebaseProject, "sub": uid,
		"email": uid + "@example.test", "auth_time": now.Unix(), "iat": now.Unix(), "exp": now.Add(time.Hour).Unix(),
	}) + "."
}
