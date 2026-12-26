package bridge

import (
	"crypto/subtle"
	"fmt"
	"math"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

// Only reviewed display content crosses this boundary. There is deliberately
// no tool invocation, URL, agent ID, message history or upstream credential.
type boardInput struct {
	Title    string        `json:"title"`
	Items    []displayTool `json:"items"`
	Voice    bool          `json:"voice"`
	Audience bool          `json:"audience"`
}
type displayTool struct {
	Kind  string        `json:"kind"`
	Title string        `json:"title"`
	Cards []displayCard `json:"cards"`

	at      int
	flipped bool
	left    time.Duration
	until   time.Time
}
type displayCard struct {
	Text    string  `json:"text"`
	Other   string  `json:"other,omitempty"`
	Done    bool    `json:"done,omitempty"`
	Seconds float64 `json:"seconds,omitempty"`
}

func labelOK(s string, size int) bool {
	return strings.TrimSpace(s) != "" && len(s) <= 1024 && utf8.RuneCountInString(s) <= size &&
		!strings.ContainsAny(s, "\r\n\x00")
}

func (input boardInput) valid() bool {
	if len(input.Items) < 1 || len(input.Items) > 20 || !labelOK(input.Title, 88) {
		return false
	}
	total, slides := 0, false
	for _, item := range input.Items {
		total += len(item.Cards)
		if total > 500 || !labelOK(item.Title, 88) || len(item.Cards) == 0 {
			return false
		}
		switch item.Kind {
		case "text", "study", "checklist", "cues":
		case "slides":
			slides = true
		case "timer":
			if len(item.Cards) != 1 || item.Cards[0].Seconds < 1 {
				return false
			}
		default:
			return false
		}
		for _, card := range item.Cards {
			pair := item.Kind == "study" || item.Kind == "slides"
			timed := item.Kind == "cues" || item.Kind == "timer" || item.Kind == "slides"
			if !labelOK(card.Text, 160) || (pair && !labelOK(card.Other, 160)) || (!pair && card.Other != "") ||
				(card.Done && item.Kind != "checklist") || (!timed && card.Seconds != 0) ||
				card.Seconds < 0 || card.Seconds > 86400 || (card.Seconds > 0 && card.Seconds < 0.1) {
				return false
			}
		}
	}
	return !input.Audience || slides
}

// The two displays get independent one-time codes and separate credentials.
// The audience credential can only see the current public slide title.
type pairing struct {
	code, token string
	expires     time.Time
	tries       int
}

func (p *pairing) issue(now time.Time) string {
	*p = pairing{code: strings.ToUpper(randomValue()[:10]), expires: now.Add(5 * time.Minute), tries: 5}
	return p.code
}
func (p *pairing) link(code string, now time.Time) string {
	if p.code == "" || p.tries == 0 || !now.Before(p.expires) {
		return ""
	}
	p.tries--
	if subtle.ConstantTimeCompare([]byte(p.code), []byte(strings.ToUpper(strings.TrimSpace(code)))) != 1 {
		return ""
	}
	*p = pairing{token: randomValue()}
	return p.token
}
func (p *pairing) authorized(header string) bool {
	return p.token != "" && subtle.ConstantTimeCompare([]byte(header), []byte("Bearer "+p.token)) == 1
}

type board struct {
	mu      sync.Mutex
	session *boardSession
	expiry  *time.Timer
}

type boardSession struct {
	boardInput
	display, audience pairing
	selection         string
	revision          int
	deadline          time.Time
	cursor            int
	menu              bool
	talking           bool
}
type panel struct {
	Selection string `json:"selection"`
	Revision  int    `json:"revision"`
	Expires   int64  `json:"expires"`
	Title     string `json:"title"`
	Kind      string `json:"kind"`
	Text      string `json:"text"`
	Tap       string `json:"tap"`
	At        int    `json:"at"`
	Count     int    `json:"count"`
	Seconds   int    `json:"seconds"`
	Running   bool   `json:"running"`
	Done      bool   `json:"done"`
}
type boardState struct {
	View         *panel `json:"view,omitempty"`
	DisplayCode  string `json:"displayCode,omitempty"`
	AudienceCode string `json:"audienceCode,omitempty"`
	Connected    bool   `json:"connected"`
	Presenting   bool   `json:"presenting"`
	Voice        bool   `json:"voice"`
	Audience     bool   `json:"audience"`
}

func (b *board) dropLocked() {
	if b.expiry != nil {
		b.expiry.Stop()
		b.expiry = nil
	}
	b.session = nil
}

func (b *board) clear() {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.dropLocked()
}

func (b *board) start(input boardInput, life time.Duration) (boardState, bool) {
	if !input.valid() {
		return boardState{}, false
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	if b.current(now) != nil {
		return boardState{}, false
	}
	s := &boardSession{boardInput: input, selection: randomValue(), revision: 1,
		deadline: now.Add(life), menu: len(input.Items) > 1}
	for i := range s.Items {
		s.Items[i].reset(0)
	}
	b.session = s
	b.expiry = time.AfterFunc(life, func() {
		b.mu.Lock()
		defer b.mu.Unlock()
		if b.session == s {
			b.dropLocked()
		}
	})
	state := s.status(now)
	state.DisplayCode = s.display.issue(now)
	if s.Audience {
		state.AudienceCode = s.audience.issue(now)
	}
	return state, true
}

// This check runs under the lock even when the expiry callback has not run.
func (b *board) current(now time.Time) *boardSession {
	if b.session != nil && !now.Before(b.session.deadline) {
		b.dropLocked()
	}
	if s := b.session; s != nil {
		tool := &s.Items[s.cursor]
		if !s.menu && tool.tick(now) {
			s.revision++
		}
	}
	return b.session
}

func (t *displayTool) reset(at int) {
	t.at, t.flipped, t.until = at, false, time.Time{}
	t.left = time.Duration(t.Cards[at].Seconds * float64(time.Second))
}
func (t *displayTool) remaining(now time.Time) time.Duration {
	if !t.until.IsZero() {
		return max(0, t.until.Sub(now))
	}
	return t.left
}
func (t *displayTool) pause(now time.Time) {
	t.left = t.remaining(now)
	t.until = time.Time{}
}
func (t *displayTool) tick(now time.Time) bool {
	changed := false
	for !t.until.IsZero() && !now.Before(t.until) {
		changed = true
		if t.at+1 == len(t.Cards) {
			t.left, t.until = 0, time.Time{}
		} else {
			next := t.until
			t.reset(t.at + 1)
			if t.left > 0 {
				t.until = next.Add(t.left)
			}
		}
	}
	return changed
}

func (s *boardSession) status(now time.Time) boardState {
	return boardState{View: s.view(now), Voice: s.Voice, Audience: s.Audience,
		Connected: s.display.token != "", Presenting: s.audience.token != ""}
}

func (s *boardSession) view(now time.Time) *panel {
	t := &s.Items[s.cursor]
	v := &panel{Selection: s.selection, Revision: s.revision, Expires: s.deadline.Unix(),
		Title: s.Title, Kind: "menu", Text: t.Title, Tap: "Open", At: s.cursor, Count: len(s.Items)}
	if s.menu {
		return v
	}
	c := t.Cards[t.at]
	v.Title, v.Kind, v.Text, v.At, v.Count, v.Done = t.Title, t.Kind, c.Text, t.at, len(t.Cards), c.Done
	v.Tap = "Tools"
	if t.at+1 < len(t.Cards) {
		v.Tap = "Next"
	}
	switch t.Kind {
	case "study":
		v.Tap = "Reveal"
		if t.flipped {
			v.Text, v.Tap = c.Other, "Question"
		}
	case "checklist":
		v.Tap = "Check"
		if c.Done {
			v.Tap = "Uncheck"
		}
	case "cues", "slides", "timer":
		if c.Seconds > 0 {
			v.Running, v.Seconds = !t.until.IsZero(), int(math.Ceil(t.remaining(now).Seconds()))
			v.Tap = "Start"
			if v.Running {
				v.Tap = "Pause"
			} else if v.Seconds == 0 {
				v.Tap = "Restart"
			}
		}
	}
	return v
}

func (s *boardSession) publicTitle() string {
	t := &s.Items[s.cursor]
	if s.Audience && !s.menu && t.Kind == "slides" {
		return t.Cards[t.at].Other
	}
	return ""
}

func (s *boardSession) home(now time.Time) {
	t := &s.Items[s.cursor]
	if t.Kind != "timer" {
		t.pause(now)
	}
	s.menu = true
}

func (s *boardSession) move(delta int, now time.Time) {
	if s.menu {
		s.cursor = (s.cursor + delta + len(s.Items)) % len(s.Items)
		return
	}
	t := &s.Items[s.cursor]
	at := min(max(t.at+delta, 0), len(t.Cards)-1)
	if at == t.at {
		return
	}
	playing := !t.until.IsZero()
	t.reset(at)
	if playing && t.left > 0 {
		t.until = now.Add(t.left)
	}
}

// All devices go through this state machine. The snapshot is independent of
// the original iPhone tools. No control operation dispatches a server request.
func (s *boardSession) act(action string, now time.Time) bool {
	t := &s.Items[s.cursor]
	switch action {
	case "home":
		s.home(now)
	case "previous":
		s.move(-1, now)
	case "next":
		s.move(1, now)
	case "tap":
		switch {
		case s.menu:
			s.menu = false
			t.tick(now)
		case t.Kind == "study":
			t.flipped = !t.flipped
		case t.Kind == "checklist":
			t.Cards[t.at].Done = !t.Cards[t.at].Done
		case t.Cards[t.at].Seconds > 0:
			if t.until.IsZero() {
				if t.left == 0 {
					t.reset(0)
				}
				t.until = now.Add(t.left)
			} else {
				t.pause(now)
			}
		case t.at+1 < len(t.Cards):
			s.move(1, now)
		default:
			s.home(now)
		}
	case "extend", "finish":
		if s.menu || t.Kind != "timer" {
			return false
		}
		if action == "finish" {
			t.until, t.left = time.Time{}, 0
		} else {
			left := min(24*time.Hour, t.remaining(now)+5*time.Minute)
			if t.until.IsZero() {
				t.left = left
			} else {
				t.until = now.Add(left)
			}
		}
	default:
		return false
	}
	s.revision++
	return true
}

func (b *board) command(prompt string) (string, bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	s := b.current(now)
	cmd := strings.Trim(strings.ToLower(strings.TrimSpace(prompt)), " .,!?")
	if cmd == "open board" {
		if s == nil || !s.Voice {
			return "Start a board with voice controls in ClawLens first.", true
		}
		s.talking = true
	}
	if s == nil || !s.talking {
		return "", false
	}
	const help = "Board controls. Say tools, open, next, previous, tap, repeat or leave board."
	t := &s.Items[s.cursor]
	switch cmd {
	case "leave board", "close board", "exit board":
		s.talking = false
		return "Voice controls closed. The board is still available on your phone.", true
	case "open board", "repeat", "read", "read card":
	case "home", "board", "tools":
		s.act("home", now)
	case "next tool", "previous tool":
		s.home(now)
		if cmd == "next tool" {
			s.act("next", now)
		} else {
			s.act("previous", now)
		}
	case "next", "next card", "next slide", "next step", "next cue":
		s.act("next", now)
	case "previous", "back", "previous card", "previous slide", "previous step", "previous cue":
		s.act("previous", now)
	case "tap":
		s.act("tap", now)
	case "open":
		if s.menu {
			s.act("tap", now)
		}
	case "check", "uncheck", "complete step":
		if s.menu || t.Kind != "checklist" {
			return help, true
		}
		if t.Cards[t.at].Done == (cmd == "uncheck") {
			s.act("tap", now)
		}
	case "flip", "reveal":
		if s.menu || t.Kind != "study" {
			return help, true
		}
		if cmd == "flip" || !t.flipped {
			s.act("tap", now)
		}
	case "start", "pause", "resume":
		if s.menu || t.Cards[t.at].Seconds == 0 {
			return help, true
		}
		if t.until.IsZero() == (cmd != "pause") {
			s.act("tap", now)
		}
	case "extend", "finish":
		if !s.act(cmd, now) {
			return help, true
		}
	default:
		if !strings.HasPrefix(cmd, "open ") {
			return help, true
		}
		found := -1
		for i, item := range s.Items {
			if strings.EqualFold(item.Title, strings.TrimPrefix(cmd, "open ")) {
				if found != -1 {
					return "Two tools share this name. Say tools, then next or previous.", true
				}
				found = i
			}
		}
		if found < 0 {
			return help, true
		}
		s.home(now)
		s.cursor = found
		s.act("tap", now)
	}
	v := s.view(now)
	suffix := ""
	if v.Done {
		suffix = " · Checked"
	}
	if v.Kind == "timer" || v.Seconds > 0 {
		suffix = fmt.Sprintf(" · %d:%02d", v.Seconds/60, v.Seconds%60)
	}
	return fmt.Sprintf("%s %d/%d · %s%s · Tap to %s", v.Title, v.At+1, v.Count, v.Text, suffix, strings.ToLower(v.Tap)), true
}
