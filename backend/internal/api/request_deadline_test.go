package api

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"mime/multipart"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// As in cmd/api, the server's own limits equal the ordinary request limit.
const (
	testRequestLimit = 300 * time.Millisecond
	testUploadLimit  = 1500 * time.Millisecond
)

// slowUploads accepts every upload after a delay.
type slowUploads struct {
	delay  time.Duration
	staged atomic.Int32
}

func (s *slowUploads) Stage(ctx context.Context, _ chat.StageUploadInput) (chat.StagedUpload, error) {
	s.staged.Add(1)
	select {
	case <-time.After(s.delay):
		return chat.StagedUpload{UploadID: uuid.New(), URL: &url.URL{}}, nil
	case <-ctx.Done():
		return chat.StagedUpload{}, ctx.Err()
	}
}

func startLimitedServer(t *testing.T, uploads chat.UploadStagingService) *httptest.Server {
	t.Helper()
	router := NewRouter(MiddlewareSet{
		Auth:              middleware.NewAuthMiddleware(wiringVerifier{}, auth.NewSessionService(time.Hour), wiringSessionRepo{}),
		ChatUploadHandler: chat.NewUploadHandler(uploads),
		Timeout:           testRequestLimit,
		ChatUploadTimeout: testUploadLimit,
	})
	router.mux.HandleFunc("GET /slow", func(_ http.ResponseWriter, r *http.Request) { <-r.Context().Done() })
	router.mux.HandleFunc("POST /read", func(w http.ResponseWriter, r *http.Request) {
		var body map[string]string
		if phttp.DecodeJSONBody(w, r, &body) {
			w.WriteHeader(http.StatusNoContent)
		}
	})
	router.mux.HandleFunc(routeRealtimeWebSocket, func(w http.ResponseWriter, r *http.Request) {
		conn, err := (&websocket.Upgrader{}).Upgrade(w, r, nil)
		if err != nil {
			t.Errorf("upgrade websocket: %v", err)
			return
		}
		defer func() { _ = conn.Close() }()
		if kind, message, err := conn.ReadMessage(); err == nil {
			_ = conn.WriteMessage(kind, message)
		}
	})
	server := httptest.NewUnstartedServer(router.Handler())
	server.Config.ReadTimeout = testRequestLimit
	server.Config.WriteTimeout = testRequestLimit
	server.Start()
	t.Cleanup(server.Close)
	return server
}

func dialServer(t *testing.T, server *httptest.Server) net.Conn {
	t.Helper()
	conn, err := net.Dial("tcp", server.Listener.Addr().String())
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	if err := conn.SetDeadline(time.Now().Add(10 * time.Second)); err != nil {
		t.Fatalf("set client deadline: %v", err)
	}
	return conn
}

func send(t *testing.T, conn net.Conn, data []byte) {
	t.Helper()
	if _, err := conn.Write(data); err != nil {
		t.Fatalf("write request: %v", err)
	}
}

func uploadRequest(t *testing.T) (head, body []byte) {
	t.Helper()
	var form bytes.Buffer
	writer := multipart.NewWriter(&form)
	part, err := writer.CreateFormFile(httpconst.FieldFile, "lesson.pdf")
	if err != nil {
		t.Fatalf("create file part: %v", err)
	}
	_, _ = part.Write([]byte("%PDF-1.7\n"))
	_ = writer.WriteField(httpconst.FieldCircleID, wiringCircleID)
	_ = writer.Close()
	head = fmt.Appendf(nil, "POST %s HTTP/1.1\r\nHost: test\r\n%s: %s\r\n%s: Bearer %s\r\n%s: %s\r\nContent-Length: %d\r\n\r\n",
		routeUploadsFilePath, httpconst.HeaderContentType, writer.FormDataContentType(),
		httpconst.HeaderAuthorization, wiringBearerToken, httpconst.HeaderSessionID, wiringSessionID, form.Len())
	return head, form.Bytes()
}

func readAnswer(t *testing.T, conn net.Conn) (status int, code string) {
	t.Helper()
	resp, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		t.Fatalf("no answer: %v", err)
	}
	defer func() { _ = resp.Body.Close() }()
	var envelope phttp.ErrorEnvelope
	if err := json.NewDecoder(resp.Body).Decode(&envelope); err != nil {
		t.Fatalf("decode answer: %v", err)
	}
	return resp.StatusCode, envelope.Error.Code
}

func TestServer_LateRequestGetsTheTimeoutError(t *testing.T) {
	uploads := &slowUploads{delay: time.Minute}
	server := startLimitedServer(t, uploads)
	uploadHead, uploadBody := uploadRequest(t)
	tests := map[string]struct {
		request []byte
		limit   time.Duration
	}{
		"slow handler":                 {[]byte("GET /slow HTTP/1.1\r\nHost: test\r\n\r\n"), testRequestLimit},
		"body that stops":              {[]byte("POST /read HTTP/1.1\r\nHost: test\r\nContent-Type: application/json\r\nContent-Length: 100\r\n\r\n{"), testRequestLimit},
		"upload that stops":            {append(bytes.Clone(uploadHead), uploadBody[:20]...), testUploadLimit},
		"upload that is not processed": {append(bytes.Clone(uploadHead), uploadBody...), testUploadLimit},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			conn := dialServer(t, server)
			start := time.Now()
			send(t, conn, tt.request)
			status, code := readAnswer(t, conn)
			if status != http.StatusServiceUnavailable || code != httpconst.ErrorCodeRequestTimeout {
				t.Errorf("answer = %d %s, want %d %s", status, code, http.StatusServiceUnavailable, httpconst.ErrorCodeRequestTimeout)
			}
			if took := time.Since(start); took < tt.limit || took > tt.limit+2*time.Second {
				t.Errorf("answered after %s, want about %s", took, tt.limit)
			}
		})
	}
	if got := uploads.staged.Load(); got != 1 {
		t.Errorf("staged uploads = %d, want only the complete one", got)
	}
}

func TestServer_UploadHasItsOwnTimeToArriveAndToBeAnswered(t *testing.T) {
	server := startLimitedServer(t, &slowUploads{delay: testRequestLimit + 100*time.Millisecond})
	conn := dialServer(t, server)
	head, body := uploadRequest(t)
	half := len(body) / 2
	send(t, conn, append(head, body[:half]...))
	time.Sleep(testRequestLimit + 100*time.Millisecond)
	send(t, conn, body[half:])
	if status, code := readAnswer(t, conn); status != http.StatusOK {
		t.Errorf("answer = %d %s, want %d", status, code, http.StatusOK)
	}
}

func TestServer_CutsOffSlowHeaders(t *testing.T) {
	server := startLimitedServer(t, &slowUploads{})
	conn := dialServer(t, server)
	send(t, conn, []byte("POST "+routeUploadsFilePath+" HTTP/1.1\r\nHost: te"))
	start := time.Now()
	_, _ = io.ReadAll(conn)
	if took := time.Since(start); took > testUploadLimit {
		t.Errorf("connection stayed open for %s", took)
	}
}

func TestServer_WebSocketOutlivesTheRequestLimits(t *testing.T) {
	server := startLimitedServer(t, &slowUploads{})
	conn, _, err := websocket.DefaultDialer.Dial("ws"+server.URL[len("http"):]+routeRealtimeWebSocketPath, nil)
	if err != nil {
		t.Fatalf("dial websocket: %v", err)
	}
	defer func() { _ = conn.Close() }()
	time.Sleep(2 * testRequestLimit)
	if err := conn.WriteMessage(websocket.TextMessage, []byte("salam")); err != nil {
		t.Fatalf("write: %v", err)
	}
	if _, message, err := conn.ReadMessage(); err != nil || string(message) != "salam" {
		t.Errorf("echo = %q, %v", message, err)
	}
}
