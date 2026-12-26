package bridge

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

// Advisor identifies one server-side destination selected by the owner. It is
// either a separate OpenClaw agent or an existing local message adapter.
// The socket name, operations and transport thread never go to a client.
type Advisor struct {
	ID     string
	Voice  bool   `json:",omitempty"`
	Agent  string `json:",omitempty"`
	Socket string `json:",omitempty"`
	Submit string `json:",omitempty"`
	Read   string `json:",omitempty"`
}

var advisorID = regexp.MustCompile(`^[a-z][a-z0-9_-]{0,31}$`)
var routeName = regexp.MustCompile(`^[a-zA-Z0-9_-]{1,64}$`)

func validAdvisors(c Config) bool {
	ids := map[string]bool{}
	if len(c.Advisors) > 12 {
		return false
	}
	for _, a := range c.Advisors {
		if !advisorID.MatchString(a.ID) || ids[a.ID] {
			return false
		}
		ids[a.ID] = true
		if a.Agent != "" {
			if !routeName.MatchString(a.Agent) || strings.EqualFold(a.Agent, c.Agent) ||
				a.Socket != "" || a.Submit != "" || a.Read != "" {
				return false
			}
		} else if !filepath.IsAbs(a.Socket) || filepath.Clean(a.Socket) != a.Socket ||
			!routeName.MatchString(a.Submit) || !routeName.MatchString(a.Read) {
			return false
		}
	}
	return true
}

func (s *Handler) findAdvisor(id string) (Advisor, bool) {
	for _, a := range s.config.Advisors {
		if a.ID == id {
			return a, true
		}
	}
	return Advisor{}, false
}

type consultRequest struct {
	ID       string `json:"id"`
	Previous string `json:"previous"`
	Question string `json:"question"`
	FollowUp bool   `json:"followUp"`
}
type consultReply struct {
	State   string `json:"state"`
	Receipt string `json:"receipt,omitempty"`
	Answer  string `json:"answer,omitempty"`
}
type conversation struct {
	consultReply
	thread    string
	turn      int
	checking  bool
	nextCheck time.Time
	expires   time.Time
	timer     *time.Timer
}
type consultations struct {
	mu          sync.Mutex
	last        map[string]*conversation
	input       voiceInput
	voiceExpiry *time.Timer
}

func (q *consultations) clear() {
	q.mu.Lock()
	defer q.mu.Unlock()
	for _, c := range q.last {
		c.timer.Stop()
	}
	q.last = nil
	q.setVoice(voiceInput{})
}

func (q *consultations) current(id string) *conversation {
	c := q.last[id]
	if c != nil && !time.Now().Before(c.expires) {
		c.timer.Stop()
		delete(q.last, id)
		return nil
	}
	return c
}

func (s *Handler) advisorRequest(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path == "/v1/advisors" {
		if r.Method != http.MethodGet {
			fail(w, 405)
			return
		}
		items := []map[string]any{}
		for _, a := range s.config.Advisors {
			items = append(items, map[string]any{"id": a.ID, "voice": a.Voice, "relay": a.Socket != ""})
		}
		respond(w, 200, map[string]any{"items": items})
		return
	}
	if r.Method != http.MethodPost {
		fail(w, 405)
		return
	}
	var input consultRequest
	if !readJSON(w, r, 16*1024, &input) {
		return
	}
	a, ok := s.findAdvisor(input.ID)
	if !ok {
		fail(w, 403)
		return
	}
	switch r.URL.Path {
	case "/v1/advisors/ask":
		result, err := s.submit(a, input)
		if err != 0 {
			fail(w, err)
			return
		}
		respond(w, 200, result)
	case "/v1/advisors/reply":
		respond(w, 200, s.latest(a))
	case "/v1/advisors/clear":
		if !s.forget(input) {
			fail(w, 409)
			return
		}
		respond(w, 200, consultReply{State: "empty"})
	}
}

func (s *Handler) forget(input consultRequest) bool {
	q := &s.inbox
	q.mu.Lock()
	defer q.mu.Unlock()
	old := q.current(input.ID)
	if old == nil {
		return true
	}
	if input.Previous != old.Receipt {
		return false
	}
	old.timer.Stop()
	delete(q.last, input.ID)
	if q.input.id == input.ID {
		q.setVoice(voiceInput{})
	}
	return true
}

func (s *Handler) submit(a Advisor, input consultRequest) (consultReply, int) {
	q := &s.inbox
	q.mu.Lock()
	defer q.mu.Unlock()
	return s.submitLocked(a, input)
}

func (s *Handler) submitLocked(a Advisor, input consultRequest) (consultReply, int) {
	q := &s.inbox
	question := strings.TrimSpace(input.Question)
	if question == "" || utf8.RuneCountInString(question) > 1400 || len(question) > 5600 {
		return consultReply{}, 400
	}
	if q.last == nil {
		q.last = make(map[string]*conversation)
	}
	old := q.current(a.ID)
	// The phone or voice review must describe the latest known turn.
	if (old == nil && (input.Previous != "" || input.FollowUp)) ||
		(old != nil && (input.Previous != old.Receipt || old.State == "sending" ||
			old.State == "waiting" || (input.FollowUp && old.State != "answered"))) {
		return consultReply{}, 409
	}
	const life = 24 * time.Hour
	c := &conversation{consultReply: consultReply{State: "sending", Receipt: randomValue()}, expires: time.Now().Add(life)}
	if old != nil {
		old.timer.Stop()
		if input.FollowUp {
			c.thread, c.turn = old.thread, old.turn+1
		}
	}
	if a.Agent != "" && c.thread == "" {
		c.thread = "advisor-" + randomValue()
	}
	q.last[a.ID] = c
	c.timer = time.AfterFunc(life, func() {
		q.mu.Lock()
		defer q.mu.Unlock()
		if q.last[a.ID] == c {
			delete(q.last, a.ID)
		}
	})
	go s.deliver(a, c, question, c.thread)
	return c.consultReply, 0
}

func (s *Handler) deliver(a Advisor, c *conversation, question, thread string) {
	state, reply := "uncertain", ""
	if a.Agent != "" {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		if answer, err := s.forward(ctx, a.Agent, thread, question); err == nil {
			state, reply = "answered", answer
		}
	} else {
		args := map[string]string{"action": "ask", "question": question}
		if thread != "" {
			args["thread"] = thread
		}
		out, err := a.call(a.Submit, args, 55*time.Second)
		switch {
		case err != nil:
		case out.State == "paused":
			state = "paused"
		case out.State == "asked" && out.Thread != "" && len(out.Thread) <= 2048 && (thread == "" || thread == out.Thread):
			state, thread = "waiting", out.Thread
		}
	}
	q := &s.inbox
	q.mu.Lock()
	defer q.mu.Unlock()
	if q.current(a.ID) == c {
		c.State, c.Answer, c.thread = state, reply, thread
	}
}

func (s *Handler) latest(a Advisor) consultReply {
	q := &s.inbox
	q.mu.Lock()
	defer q.mu.Unlock()
	return s.checkLocked(a)
}

func (s *Handler) checkLocked(a Advisor) consultReply {
	q := &s.inbox
	c := q.current(a.ID)
	if c == nil {
		return consultReply{State: "empty"}
	}
	if c.State == "waiting" && !c.checking && !time.Now().Before(c.nextCheck) {
		c.checking = true
		c.nextCheck = time.Now().Add(5 * time.Second)
		go s.refreshAdvisor(a, c, c.thread, c.turn)
	}
	return c.consultReply
}

func (s *Handler) refreshAdvisor(a Advisor, c *conversation, thread string, turn int) {
	out, err := a.call(a.Read, map[string]string{"action": "status", "thread": thread}, 10*time.Second)
	q := &s.inbox
	q.mu.Lock()
	defer q.mu.Unlock()
	if q.current(a.ID) != c {
		return
	}
	c.checking = false
	// A transport can return a prior answer while a follow-up is pending.
	if err != nil || out.Thread != thread || len(out.Earlier) != turn {
		return
	}
	if out.State == "answered" && strings.TrimSpace(out.Answer) != "" && len(out.Answer) <= 64000 {
		c.State, c.Answer = "answered", strings.TrimSpace(out.Answer)
	} else if out.State == "stalled" {
		c.State = "stalled"
	}
}

type relayResult struct {
	State   string            `json:"state"`
	Answer  string            `json:"answer"`
	Thread  string            `json:"thread"`
	Earlier []json.RawMessage `json:"earlier"`
}

func (a Advisor) call(tool string, args map[string]string, limit time.Duration) (relayResult, error) {
	conn, err := net.DialTimeout("unix", a.Socket, 2*time.Second)
	if err != nil {
		return relayResult{}, err
	}
	defer conn.Close()
	if err = conn.SetDeadline(time.Now().Add(limit)); err != nil {
		return relayResult{}, err
	}
	if err = json.NewEncoder(conn).Encode(map[string]any{"tool": tool, "args": args}); err != nil {
		return relayResult{}, err
	}
	const max = 512 * 1024
	var result struct {
		Result *relayResult `json:"result"`
	}
	data, err := io.ReadAll(io.LimitReader(conn, max+1))
	if err != nil || len(data) > max || json.Unmarshal(data, &result) != nil || result.Result == nil {
		return relayResult{}, errors.New("invalid reply from local adapter")
	}
	return *result.Result, nil
}
