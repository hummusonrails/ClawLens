package bridge

import (
	"embed"
	"net/http"
	"strings"
	"time"
)

//go:embed web/*
var assets embed.FS

type control struct {
	Selection string `json:"selection"`
	Revision  int    `json:"revision"`
	Action    string `json:"action"`
}

func (c control) apply(s *boardSession, now time.Time) int {
	// A late tap or a retried POST cannot act on a new card or a new board.
	if s == nil || c.Selection != s.selection || c.Revision != s.revision {
		return http.StatusConflict
	}
	if !s.act(c.Action, now) {
		return http.StatusBadRequest
	}
	return 0
}

func (b *board) phone(w http.ResponseWriter, r *http.Request) {
	var update control
	switch {
	case r.URL.Path == "/v1/board" && r.Method == http.MethodPut:
		var input boardInput
		if !readJSON(w, r, 512*1024, &input) {
			return
		}
		status, ok := b.start(input, time.Hour)
		if !ok {
			if input.valid() {
				fail(w, 409)
			} else {
				fail(w, 400)
			}
			return
		}
		respond(w, 200, status)
		return
	case r.URL.Path == "/v1/board" && (r.Method == http.MethodGet || r.Method == http.MethodDelete):
	case r.URL.Path != "/v1/board" && r.Method == http.MethodPost:
		if !readJSON(w, r, 1024, &update) {
			return
		}
	default:
		fail(w, 405)
		return
	}
	status, code := b.operate(r.Method, r.URL.Path, r.Header.Get("If-Match"), update)
	if code != 0 {
		fail(w, code)
		return
	}
	respond(w, 200, status)
}

func (b *board) operate(method, path, match string, update control) (boardState, int) {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	s := b.current(now)
	if method == http.MethodDelete {
		if s != nil && match != `"`+s.selection+`"` {
			return boardState{}, 409
		}
		b.dropLocked()
		return boardState{}, 0
	}
	if method == http.MethodGet {
		if s == nil {
			return boardState{}, 0
		}
		return s.status(now), 0
	}
	if s == nil || s.selection != update.Selection {
		return boardState{}, 409
	}
	if path == "/v1/board/relink" {
		if s.revision != update.Revision {
			return boardState{}, 409
		}
		out := s.status(now)
		switch update.Action {
		case "display":
			out.DisplayCode = s.display.issue(now)
			out.Connected = false
		case "audience":
			if !s.Audience {
				return boardState{}, 403
			}
			out.AudienceCode = s.audience.issue(now)
			out.Presenting = false
		default:
			return boardState{}, 400
		}
		s.revision++
		out.View.Revision = s.revision
		return out, 0
	}
	if code := update.apply(s, now); code != 0 {
		return boardState{}, code
	}
	return s.status(now), 0
}

func (b *board) web(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("Permissions-Policy", "microphone=(), camera=(), geolocation=()")
	w.Header().Set("X-Frame-Options", "DENY")
	path := r.URL.Path
	audience := strings.HasPrefix(path, "/slides/")
	name, mimeType := "", ""
	switch path {
	case "/lens/", "/slides/":
		name, mimeType = "index.html", "text/html"
	case "/lens/app.js", "/slides/app.js":
		name, mimeType = "app.js", "text/javascript"
	case "/lens/app.css", "/slides/app.css":
		name, mimeType = "app.css", "text/css"
	case "/lens/device.js":
		name, mimeType = "device.js", "text/javascript"
	case "/lens/even.js":
		name, mimeType = "even.js", "text/javascript"
	case "/lens/pretext.js":
		name, mimeType = "pretext.js", "text/javascript"
	case "/lens/NOTICE":
		name, mimeType = "NOTICE", "text/plain"
	case "/lens/link", "/slides/link", "/lens/state", "/slides/state", "/lens/control":
	default:
		fail(w, 404)
		return
	}
	if name != "" {
		if r.Method != http.MethodGet {
			fail(w, 405)
			return
		}
		data, err := assets.ReadFile("web/" + name)
		if err != nil {
			fail(w, 404)
			return
		}
		w.Header().Set("Content-Type", mimeType+"; charset=utf-8")
		_, _ = w.Write(data)
		return
	}
	// Never allow a site to pair a browser by embedding a form.
	if r.Header.Get("Sec-Fetch-Site") == "cross-site" {
		fail(w, 403)
		return
	}
	var update control
	var link struct {
		Code string `json:"code"`
	}
	switch {
	case strings.HasSuffix(path, "/link") && r.Method == http.MethodPost:
		if !readJSON(w, r, 256, &link) {
			return
		}
	case strings.HasSuffix(path, "/state") && r.Method == http.MethodGet:
	case path == "/lens/control" && r.Method == http.MethodPost:
		if !readJSON(w, r, 1024, &update) {
			return
		}
	default:
		fail(w, 405)
		return
	}
	var auth string
	if len(r.Header.Values("Authorization")) == 1 {
		auth = r.Header.Get("Authorization")
	}
	response, code := b.display(path, auth, link.Code, update, audience)
	if code != 0 {
		fail(w, code)
		return
	}
	respond(w, 200, response)
}

func (b *board) display(path, auth, code string, update control, audience bool) (any, int) {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	s := b.current(now)
	if s == nil {
		return nil, 401
	}
	slot := &s.display
	if audience {
		slot = &s.audience
	}
	if strings.HasSuffix(path, "/link") {
		token := slot.link(code, now)
		if token == "" {
			return nil, 401
		}
		return map[string]string{"token": token}, 0
	}
	if !slot.authorized(auth) {
		return nil, 401
	}
	if audience {
		return map[string]string{"title": s.publicTitle()}, 0
	}
	if path == "/lens/control" {
		if failure := update.apply(s, now); failure != 0 {
			return nil, failure
		}
	}
	return s.view(now), 0
}
