package bridge

import (
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

const sharedExample = `{"title":"My studio","voice":true,"audience":true,"items":[
{"kind":"slides","title":"Rehearsal","cards":[{"text":"Private cue","other":"Opening"},{"text":"Breathe","other":"Closing"}]},
{"kind":"study","title":"Languages","cards":[{"text":"Salut","other":"Hello"}]},
{"kind":"checklist","title":"Kit","cards":[{"text":"Cable"},{"text":"Charger"}]}
]}`

func decode[T any](t *testing.T, raw string) T {
	t.Helper()
	var result T
	if err := json.Unmarshal([]byte(raw), &result); err != nil {
		t.Fatal("invalid test response")
	}
	return result
}
func encode(t *testing.T, input any) string {
	t.Helper()
	data, err := json.Marshal(input)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func TestDisplayScopeAndRevocation(t *testing.T) {
	c := testConfig("")
	s := newServer(c)
	defer s.board.clear()
	start := func() boardState {
		return decode[boardState](t, invoke(t, s, c.PhoneToken, "PUT", "/v1/board", sharedExample, 200))
	}
	link := func(dest, code string, status int) string {
		response := invoke(t, s, "", "POST", "/"+dest+"/link", encode(t, map[string]string{"code": code}), status)
		return decode[map[string]string](t, response)["token"]
	}
	state := start()
	if len(state.DisplayCode) != 10 || len(state.AudienceCode) != 10 || state.DisplayCode == state.AudienceCode {
		t.Fatal("invalid pairing")
	}
	link("slides", state.DisplayCode, 401)
	display := link("lens", state.DisplayCode, 200)
	link("lens", state.DisplayCode, 401)
	audience := link("slides", state.AudienceCode, 200)
	if display == audience || display == "" || audience == "" {
		t.Fatal("credentials not isolated")
	}
	for _, row := range []struct {
		key, method, path string
		code              int
	}{
		{c.GlassesToken, "GET", "/v1/board", 403}, {c.GlassesToken, "GET", "/lens/state", 401},
		{display, "GET", "/v1/models", 401}, {display, "GET", "/v1/board", 401},
		{display, "GET", "/slides/state", 401}, {display, "POST", chatRoute, 401},
		{audience, "GET", "/lens/state", 401}, {audience, "POST", "/lens/control", 401},
		{audience, "POST", "/slides/control", 404}, {display, "GET", "/lens/state?key=test", 401},
	} {
		invoke(t, s, row.key, row.method, row.path, "{}", row.code)
	}
	if view := invoke(t, s, c.PhoneToken, "GET", "/v1/board", "", 200); strings.Contains(view, "Code") || strings.Contains(view, "Private cue") {
		t.Fatal("codes or unselected content leaked")
	}
	input := control{Selection: state.View.Selection, Revision: state.View.Revision, Action: "tap"}
	result := invoke(t, s, display, "POST", "/lens/control", encode(t, input), 200)
	if !strings.Contains(result, "Private cue") {
		t.Fatal("missing presenter cue")
	}
	title := invoke(t, s, audience, "GET", "/slides/state", "", 200)
	if title != "{\"title\":\"Opening\"}\n" {
		t.Fatal("more than a title on the audience screen")
	}
	invoke(t, s, display, "POST", "/lens/control", encode(t, input), 409)
	input.Action = "next"
	input.Revision++
	invoke(t, s, c.PhoneToken, "POST", "/v1/board/control", encode(t, input), 200)
	if !strings.Contains(invoke(t, s, audience, "GET", "/slides/state", "", 200), "Closing") {
		t.Fatal("audience out of sync")
	}
	input.Action = "display"
	invoke(t, s, c.PhoneToken, "POST", "/v1/board/relink", encode(t, input), 409)
	input.Revision++
	refresh := decode[boardState](t, invoke(t, s, c.PhoneToken, "POST", "/v1/board/relink", encode(t, input), 200))
	invoke(t, s, display, "GET", "/lens/state", "", 401)
	display = link("lens", refresh.DisplayCode, 200)
	invoke(t, s, c.PhoneToken, "PUT", "/v1/board", sharedExample, 409)
	if _, code := s.board.operate("DELETE", "/v1/board", "\""+state.View.Selection+"\"", control{}); code != 0 {
		t.Fatal("board did not end")
	}
	updated := start()
	for _, pair := range [][2]string{{display, "/lens/state"}, {audience, "/slides/state"}} {
		invoke(t, s, pair[0], "GET", pair[1], "", 401)
	}
	req := httptest.NewRequest("DELETE", "/v1/board", nil)
	req.Header.Set("Authorization", "Bearer "+c.PhoneToken)
	for _, row := range []struct {
		selection string
		code      int
	}{{state.View.Selection, 409}, {updated.View.Selection, 200}} {
		req.Header.Set("If-Match", `"`+row.selection+`"`)
		w := httptest.NewRecorder()
		s.ServeHTTP(w, req)
		if w.Code != row.code {
			t.Fatal("stale deletion")
		}
	}
	link("lens", updated.DisplayCode, 401)
}

func TestBoardLimitsAndExpiry(t *testing.T) {
	in := decode[boardInput](t, sharedExample)
	for _, bad := range []string{
		strings.Replace(sharedExample, `"slides"`, `"execute"`, 1),
		strings.Replace(sharedExample, `"other":"Opening"`, `"other":""`, 1),
		strings.Replace(sharedExample, "Charger", strings.Repeat("X", 161), 1),
		strings.Replace(sharedExample, `"text":"Cable"`, `"text":"Cable","seconds":-1`, 1),
		strings.Replace(sharedExample, `"text":"Cable"`, `"text":"Cable","other":"outside"`, 1),
	} {
		if decode[boardInput](t, bad).valid() {
			t.Fatal("invalid board accepted")
		}
	}
	var b board
	defer b.clear()
	input, ok := b.start(in, -time.Second)
	if !ok {
		t.Fatal("rejected valid board")
	}
	if _, code := b.display("/lens/link", "", input.DisplayCode, control{}, false); code != 401 {
		t.Fatal("expired board")
	}
	var p pairing
	now := time.Now()
	code := p.issue(now)
	for i := 0; i < 5; i++ {
		p.link("!", now)
	}
	if p.link(code, now) != "" || p.link(p.issue(now), now.Add(5*time.Minute)) != "" {
		t.Fatal("reused or expired code")
	}
}

func TestVoiceBoardNeverForwards(t *testing.T) {
	s := newServer(testConfig(""))
	defer s.board.clear()
	input := decode[boardInput](t, sharedExample)
	s.board.start(input, time.Hour)
	for _, v := range [][2]string{
		{"open board", "Rehearsal"}, {"open Languages", "Salut"}, {"flip", "Hello"},
		{"something unexpected", "Board controls"}, {"open Kit", "Cable"}, {"complete step", "Checked"},
		{"complete step", "Checked"}, {"next", "Charger"}, {"open Rehearsal", "Private cue"},
		{"next slide", "Breathe"}, {"leave board", "closed"},
	} {
		actual, handled := s.localCommand(v[0])
		if !handled || !strings.Contains(actual, v[1]) {
			t.Fatalf("incorrect behavior for %q", v[0])
		}
	}
	if _, handled := s.localCommand("hello"); handled {
		t.Fatal("voice mode did not exit")
	}
}

func TestTimersAndPacing(t *testing.T) {
	now := time.Unix(1000, 0)
	item := displayTool{Kind: "cues", Cards: []displayCard{{Seconds: 15}, {Seconds: 30}, {Seconds: 15}}}
	item.reset(0)
	s := boardSession{boardInput: boardInput{Items: []displayTool{item}}}
	s.act("tap", now)
	cue := &s.Items[0]
	if !cue.tick(now.Add(46*time.Second)) || cue.at != 2 || cue.remaining(now.Add(46*time.Second)) != 14*time.Second {
		t.Fatal("late swipe skipped pacing")
	}
	s.act("home", now.Add(50*time.Second))
	if cue.remaining(now.Add(time.Hour)) != 10*time.Second {
		t.Fatal("rehearsal kept running after leaving")
	}
	timer := displayTool{Kind: "timer", Cards: []displayCard{{Seconds: 60}}}
	timer.reset(0)
	s.Items[0] = timer
	s.menu = false
	s.act("tap", now)
	s.act("tap", now.Add(16*time.Second))
	s.act("extend", now.Add(17*time.Second))
	if s.view(now.Add(time.Hour)).Seconds != 344 {
		t.Fatal("paused timer shifted")
	}
	s.act("finish", now)
	if s.view(now).Seconds != 0 {
		t.Fatal("timer not finished")
	}
}
