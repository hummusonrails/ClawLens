package bridge

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func testConfig(origin string) Config {
	return Config{Gateway: origin, Agent: "reader", GatewayToken: randomValue(), PhoneToken: randomValue(), GlassesToken: randomValue()}
}

func invoke(t *testing.T, s *Handler, token, method, path, input string, code int) string {
	t.Helper()
	req := httptest.NewRequest(method, path, strings.NewReader(input))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	req.Header.Set("x-openclaw-agent-id", "main")
	req.Header.Set("x-openclaw-session-key", "client-selected")
	req.Header.Set("Content-Type", "application/json; charset=utf-8")
	w := httptest.NewRecorder()
	s.ServeHTTP(w, req)
	if w.Code != code || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("%s %s expected %d with no-store, got %d", method, path, code, w.Code)
	}
	return w.Body.String()
}

const phoneID = "clawlens-00000000-0000-4000-8000-000000000001"

func chat(prompt string) string {
	body, _ := json.Marshal(map[string]any{
		"user": phoneID, "model": "openclaw", "tools": []string{"unused"}, "messages": []message{{"user", prompt}},
	})
	return string(body)
}

func TestTokenBoundaries(t *testing.T) {
	c := testConfig("")
	s := newServer(c)
	for _, item := range []struct {
		token, method, path, input string
		code                       int
	}{
		{"", "GET", "/v1/models", "", 401},
		{c.GatewayToken, "GET", "/v1/models", "", 401},
		{randomValue(), "POST", chatRoute, chat("read page"), 401},
		{c.GlassesToken, "GET", "/v1/models?token=ignored", "", 401},
		{c.PhoneToken, "GET", "/v1/%6dodels", "", 401},
		{c.GlassesToken, "GET", "/v1/reading", "", 403},
		{c.GlassesToken, "PUT", "/v1/reading", `{"pages":["one"]}`, 403},
		{c.GlassesToken, "DELETE", "/v1/reading", "", 403},
		{c.PhoneToken, "PUT", "/v1/reading", `{"pages":[]}`, 400},
		{c.PhoneToken, "PUT", "/v1/reading", strings.Repeat("x", 512*1024+1), 413},
		{c.PhoneToken, "POST", chatRoute, strings.ReplaceAll(chat("hi"), phoneID, "other"), 400},
		{c.PhoneToken, "POST", chatRoute, strings.Replace(chat("hi"), "openclaw", "openclaw/other", 1), 400},
		{c.PhoneToken, "POST", chatRoute, strings.Replace(chat("hi"), `"role":"user"`, `"role":"system"`, 1), 400},
		{c.GlassesToken, "POST", chatRoute, chat(strings.Repeat("x", 8001)), 400},
		{c.GlassesToken, "POST", chatRoute, `{"stream":true,"messages":[{"role":"user","content":"hi"}]}`, 400},
		{c.GlassesToken, "GET", "/admin", "", 404},
	} {
		invoke(t, s, item.token, item.method, item.path, item.input, item.code)
	}
	for token, want := range map[string]bool{c.GlassesToken: false, c.PhoneToken: true} {
		data := invoke(t, s, token, "GET", "/v1/models", "", 200)
		if strings.Contains(data, "voiceReader") != want {
			t.Error("wrong capability for credential")
		}
	}
}

func TestReadingStaysOutOfChat(t *testing.T) {
	var upstream atomic.Int32
	host := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { upstream.Add(1) }))
	defer host.Close()
	c := testConfig(host.URL)
	s := newServer(c)
	defer s.reader.clear()
	invoke(t, s, c.PhoneToken, "PUT", "/v1/reading", `{"pages":["morning","evening"]}`, 200)
	invoke(t, s, c.PhoneToken, "PUT", "/v1/reading", `{"pages":[""]}`, 400)
	for _, step := range [][2]string{{"read page", "1/2  morning"}, {"Go back!", "1/2  morning"}, {"NEXT PAGE.", "2/2  evening"},
		{"repeat", "2/2  evening"}, {"next", "2/2  evening"}, {"an unrecognized question", "Reading mode"},
		{"previous page", "1/2  morning"}, {"end reading", "Reading cleared"}, {"read page", "No reading"}} {
		result := invoke(t, s, c.GlassesToken, "POST", chatRoute, chat(step[0]), 200)
		if !strings.Contains(result, step[1]) {
			t.Fatalf("unexpected result for %q", step[0])
		}
	}
	invoke(t, s, c.PhoneToken, "PUT", "/v1/reading", `{"pages":["private text"]}`, 200)
	invoke(t, s, c.PhoneToken, "DELETE", "/v1/reading", "", 200)
	if !strings.Contains(invoke(t, s, c.GlassesToken, "POST", chatRoute, chat("read page"), 200), "No reading") {
		t.Fatal("not cleared")
	}
	if upstream.Load() != 0 {
		t.Fatal("reading mode contacted the agent")
	}
}

func TestExpiryAndReplacement(t *testing.T) {
	var r reader
	defer r.clear()
	for _, pages := range [][]string{make([]string, 501), {strings.Repeat("x", 4097)}} {
		if _, ok := r.start(pages, time.Hour); ok {
			t.Fatal("unbounded session")
		}
	}
	r.start([]string{"private"}, -time.Second)
	if r.position() != (progress{}) {
		t.Fatal("expired readings must have no position")
	}
	if reply, handled := r.command("read page"); !handled || strings.Contains(reply, "private") {
		t.Fatal("stale page")
	}
	var all sync.WaitGroup
	for index := 0; index < 20; index++ {
		all.Add(1)
		go func() {
			defer all.Done()
			r.start([]string{"transient"}, time.Nanosecond)
			r.command("next page")
		}()
	}
	all.Wait()
	r.start([]string{"new"}, time.Hour)
	if reply, _ := r.command("read page"); reply != "1/1  new" {
		t.Fatal("old expiration cleared a new session")
	}
}

func TestResumeMatchesOnlyLiveSelection(t *testing.T) {
	c := testConfig("")
	s := newServer(c)
	defer s.reader.clear()
	query := func(method, body string) progress {
		raw := invoke(t, s, c.PhoneToken, method, "/v1/reading", body, 200)
		var value progress
		if json.Unmarshal([]byte(raw), &value) != nil || strings.Contains(raw, "private") {
			t.Fatal("progress must include only position metadata")
		}
		return value
	}
	const text = `{"pages":["private one","private two"]}`
	before := query("PUT", text)
	invoke(t, s, c.GlassesToken, "POST", chatRoute, chat("next page"), 200)
	after := query("GET", "")
	if before.Selection == "" || before.Index != 0 || before.Pages != 2 || after.Index != 1 ||
		after.Selection != before.Selection || after.Pages != before.Pages {
		t.Fatal("the phone should be able to resume at the same card as the glasses")
	}
	if next := query("PUT", text); next.Index != 0 || next.Selection == before.Selection {
		t.Fatal("a replacement needs a fresh identifier even for the same text")
	}
	invoke(t, s, c.PhoneToken, "DELETE", "/v1/reading", "", 200)
	if query("GET", "") != (progress{}) {
		t.Fatal("position survived clearing")
	}
}

func TestRoutingAndSessionIsolation(t *testing.T) {
	var requests []string
	var mu sync.Mutex
	c := testConfig("")
	host := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer "+c.GatewayToken || r.URL.Path != chatRoute ||
			r.Header.Get("x-openclaw-session-key") != "" || r.Header.Get("x-openclaw-agent-id") != "" {
			t.Error("routing or credentials came from the caller")
		}
		var input map[string]any
		if json.NewDecoder(r.Body).Decode(&input) != nil || len(input) != 4 || input["model"] != "openclaw/reader" || input["stream"] != false {
			t.Error("unexpected outbound body")
		}
		mu.Lock()
		requests = append(requests, input["user"].(string))
		mu.Unlock()
		io.WriteString(w, `{"choices":[{"message":{"content":"answer","internal":"discard"}}],"debug":"discard"}`)
	}))
	defer host.Close()
	c.Gateway = host.URL
	s := newServer(c)
	for _, token := range []string{c.GlassesToken, c.PhoneToken, c.GlassesToken} {
		output := invoke(t, s, token, "POST", chatRoute, chat("hello"), 200)
		if !strings.Contains(output, "answer") || strings.Contains(output, "discard") {
			t.Fatal("unexpected response fields")
		}
	}
	mu.Lock()
	defer mu.Unlock()
	if len(requests) != 3 || requests[0] != requests[2] || requests[0] == phoneID || requests[1] != phoneID {
		t.Fatal("mixed or unstable conversation identity")
	}
}

func TestNoRedirectOrErrorDisclosure(t *testing.T) {
	var hits atomic.Int32
	destination := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { hits.Add(1) }))
	defer destination.Close()
	for _, status := range []int{200, 307, 403, 500} {
		host := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Location", destination.URL)
			w.WriteHeader(status)
			io.WriteString(w, "private diagnostics")
		}))
		c := testConfig(host.URL)
		output := invoke(t, newServer(c), c.GlassesToken, "POST", chatRoute, chat("hello"), 502)
		host.Close()
		if strings.Contains(output, "private") || hits.Load() != 0 {
			t.Fatal("exposed an upstream error or followed a redirect")
		}
	}
}

func TestPrivateConfig(t *testing.T) {
	path := filepath.Join(t.TempDir(), "bridge.json")
	if Initialize(path) != nil || Initialize(path) == nil {
		t.Fatal("config must be created exactly once")
	}
	if _, err := LoadConfig(path); err == nil {
		t.Fatal("incomplete settings accepted")
	}
	c := testConfig("http://127.0.0.1:18789")
	data, _ := json.Marshal(c)
	if err := os.WriteFile(path, data, 0600); err != nil {
		t.Fatal(err)
	}
	if got, err := LoadConfig(path); err != nil || !reflect.DeepEqual(got, c) {
		t.Fatal("valid local config failed")
	}
	if err := os.Chmod(path, 0644); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadConfig(path); err == nil {
		t.Fatal("public Config accepted")
	}
	for _, origin := range []string{"http://example.org", "http://127.0.0.1:0", "http://127.0.0.1:8787/v1", "http://user@127.0.0.1:8787"} {
		if testConfig(origin).validate() == nil {
			t.Fatal("unsafe origin accepted")
		}
	}
	c.GlassesToken = c.PhoneToken
	if c.validate() == nil {
		t.Fatal("shared credentials accepted")
	}
}

func TestGlassesClientVariantsCannotUsePhoneAccess(t *testing.T) {
	c := testConfig("")
	s := newServer(c)
	const parts = `{"model":"openclaw","messages":[{"role":"user","content":[{"type":"text","text":"read"},{"text":"page"}]}]}`
	for _, row := range []struct {
		path, legacy, bearer, body string
		status                     int
	}{
		{"/", c.GlassesToken, "", parts, 200},
		{"/v1", "", c.GlassesToken, parts, 200},
		{chatRoute, c.GlassesToken, c.PhoneToken, parts, 401},
		{"/v1/board", c.PhoneToken, "", "", 401},
		{"/v1/advisors", c.GlassesToken, "", "", 403},
		{"/", "", c.PhoneToken, chat("hello"), 403},
		{chatRoute, "", c.GlassesToken, strings.Replace(parts, `"type":"text"`, `"type":"image"`, 1), 400},
	} {
		req := httptest.NewRequest("POST", row.path, strings.NewReader(row.body))
		req.Header.Set("Content-Type", "application/json")
		if row.legacy != "" {
			req.Header.Set("Access-Token", row.legacy)
		}
		if row.bearer != "" {
			req.Header.Set("Authorization", "Bearer "+row.bearer)
		}
		w := httptest.NewRecorder()
		s.ServeHTTP(w, req)
		if w.Code != row.status || (w.Code == 200 && !strings.Contains(w.Body.String(), "No reading")) {
			t.Fatalf("wrong status for client on %s: %d", row.path, w.Code)
		}
	}
}
