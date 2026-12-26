package bridge

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func awaitState(t *testing.T, s *Handler, a Advisor, state string) consultReply {
	t.Helper()
	until := time.Now().Add(3 * time.Second)
	for time.Now().Before(until) {
		reply := s.latest(a)
		if reply.State == state {
			return reply
		}
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatal("no response in expected state")
	return consultReply{}
}

func TestSecondaryVoiceReview(t *testing.T) {
	var sends atomic.Int32
	fake := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Model    string
			User     string
			Messages []message
		}
		if json.NewDecoder(r.Body).Decode(&body) != nil || body.Model != "openclaw/other" ||
			!strings.HasPrefix(body.User, "advisor-") || len(body.Messages) != 1 {
			t.Error("misrouted message")
		}
		sends.Add(1)
		answer(w, "A short reply")
	}))
	defer fake.Close()
	a := Advisor{ID: "editor", Agent: "other", Voice: true}
	c := testConfig(fake.URL)
	c.Advisors = []Advisor{a, {ID: "second", Agent: "alternate"}}
	if err := c.validate(); err != nil {
		t.Fatal(err)
	}
	s := newServer(c)
	defer s.inbox.clear()
	for _, action := range []string{"ask", "reply", "clear"} {
		invoke(t, s, c.GlassesToken, "POST", "/v1/advisors/"+action, "{}", 403)
	}
	invoke(t, s, c.PhoneToken, "POST", "/v1/advisors/ask", `{"id":"other","question":"test"}`, 403)
	voice := func(text, expect string) {
		t.Helper()
		data := invoke(t, s, c.GlassesToken, "POST", chatRoute, chat(text), 200)
		if !strings.Contains(data, expect) {
			t.Fatalf("unexpected voice interaction for %q", text)
		}
	}
	voice("Ask second", "iPhone only")
	voice("Ask editor something", "Nothing sent")
	voice("Ask editor", "review")
	voice("A question", "send question")
	voice("Cancel", "closed")
	voice("send question", "Nothing sent")
	voice("Ask editor", "review")
	voice(strings.Repeat("abc ", 42), "1/2")
	voice("send question", "1/2")
	voice("next", "2/2")
	if sends.Load() != 0 {
		t.Fatal("unapproved request")
	}
	voice("send question", "Checking")
	voice("send question", "Nothing sent")
	first := awaitState(t, s, a, "answered")
	voice("last reply from editor", "A short reply")
	voice("follow up", "review")
	voice("Details?", "send question")
	if _, code := s.submit(a, consultRequest{ID: a.ID, Previous: first.Receipt, Question: "On another device"}); code != 0 {
		t.Fatal("phone request refused")
	}
	voice("send question", "Nothing sent")
	second := awaitState(t, s, a, "answered")
	if sends.Load() != 2 || second.Receipt == first.Receipt || s.forget(consultRequest{ID: a.ID, Previous: first.Receipt}) {
		t.Fatal("turn mismatch")
	}
	if !s.forget(consultRequest{ID: a.ID, Previous: second.Receipt}) || s.latest(a).State != "empty" {
		t.Fatal("reply not cleared")
	}
}

func TestLocalAdapterFollowsOnlyReviewedTurn(t *testing.T) {
	path, err := os.MkdirTemp("", "cl-")
	if err != nil {
		t.Fatal(err)
	}
	defer os.Remove(path)
	a := Advisor{ID: "guide", Socket: filepath.Join(path, "peer"), Submit: "ask_peer", Read: "read_peer"}
	listener, err := net.Listen("unix", a.Socket)
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	c := testConfig("http://127.0.0.1:18789")
	c.Advisors = []Advisor{a}
	if err := c.validate(); err != nil {
		t.Fatal(err)
	}
	s := newServer(c)
	defer s.inbox.clear()
	var sent atomic.Int32
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			var input struct {
				Tool string
				Args map[string]string
			}
			// A JSON decoder can stop just before the newline. Closing with
			// unread data resets the peer on Linux, even after a valid reply.
			line, err := bufio.NewReader(conn).ReadBytes('\n')
			if err != nil || json.Unmarshal(line, &input) != nil {
				t.Error("bad adapter request")
				conn.Close()
				return
			}
			if input.Tool == a.Submit {
				n := sent.Add(1)
				if input.Args["action"] != "ask" || (n == 1 && input.Args["thread"] != "") || (n == 2 && input.Args["thread"] != "local") {
					t.Error("wrong adapter conversation")
				}
				fmt.Fprintln(conn, `{"result":{"state":"asked","thread":"local"}}`)
			} else if input.Tool == a.Read && input.Args["action"] == "status" && input.Args["thread"] == "local" {
				// The adapter keeps returning the first answer during the follow-up.
				fmt.Fprintln(conn, `{"result":{"state":"answered","thread":"local","earlier":[],"answer":"A first reply"}}`)
			} else {
				t.Error("unapproved operation")
			}
			conn.Close()
		}
	}()
	defer func() { listener.Close(); <-finished }()
	request := consultRequest{ID: a.ID, Question: "short question"}
	if _, code := s.submit(a, request); code != 0 {
		t.Fatal("submission refused")
	}
	first := awaitState(t, s, a, "answered")
	if first.Answer != "A first reply" {
		t.Fatal("missing response")
	}
	if _, code := s.submit(a, request); code != 409 {
		t.Fatal("replayed submission")
	}
	request.FollowUp = true
	request.Previous = first.Receipt
	if _, code := s.submit(a, request); code != 0 {
		t.Fatal("follow-up refused")
	}
	next := awaitState(t, s, a, "waiting")
	until := time.Now().Add(time.Second)
	for {
		s.inbox.mu.Lock()
		checking := s.inbox.last[a.ID].checking
		s.inbox.mu.Unlock()
		if !checking {
			break
		}
		if time.Now().After(until) {
			t.Fatal("adapter did not return")
		}
		time.Sleep(time.Millisecond)
	}
	if got := s.latest(a); got.State != "waiting" || got.Answer != "" || got.Receipt != next.Receipt || sent.Load() != 2 {
		t.Fatal("returned stale answer or queried twice")
	}
	if data := invoke(t, s, c.PhoneToken, "GET", "/v1/advisors", "", 200); strings.Contains(data, a.Socket) || strings.Contains(data, a.Submit) {
		t.Fatal("local setup leaked")
	}
}
