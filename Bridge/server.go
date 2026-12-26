package bridge

import (
	"bytes"
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"regexp"
	"strings"
	"sync"
	"time"
)

// Handler serves a single user behind a private HTTPS origin.
type Handler struct {
	config         Config
	client         *http.Client
	reader         reader
	board          board
	inbox          consultations
	voiceGate      sync.Mutex
	glassesSession string
	busy           chan struct{}
}

// New validates an owner-supplied configuration before it can handle requests.
// Keep one instance per user. The caller must provide private transport.
func New(c Config) (*Handler, error) {
	c.Advisors = append([]Advisor(nil), c.Advisors...)
	if err := c.validate(); err != nil {
		return nil, err
	}
	return newServer(c), nil
}

// Close drops in-memory display state once the HTTP server has stopped.
func (s *Handler) Close() {
	s.reader.clear()
	s.board.clear()
	s.inbox.clear()
	s.client.CloseIdleConnections()
}

func newServer(c Config) *Handler {
	return &Handler{
		config: c,
		client: &http.Client{
			Timeout:       50 * time.Second,
			CheckRedirect: func(_ *http.Request, _ []*http.Request) error { return http.ErrUseLastResponse },
			Transport:     &http.Transport{Proxy: nil, MaxResponseHeaderBytes: 16 * 1024, IdleConnTimeout: 45 * time.Second},
		},
		glassesSession: "glasses-" + randomValue(),
		busy:           make(chan struct{}, 1),
	}
}

func respond(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func fail(w http.ResponseWriter, code int) {
	respond(w, code, map[string]string{"error": http.StatusText(code)})
}

func readJSON(w http.ResponseWriter, r *http.Request, max int64, result any) bool {
	kind, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || kind != "application/json" {
		fail(w, http.StatusUnsupportedMediaType)
		return false
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, max))
	if err != nil {
		fail(w, http.StatusRequestEntityTooLarge)
		return false
	}
	if json.Unmarshal(data, result) != nil {
		fail(w, http.StatusBadRequest)
		return false
	}
	return true
}

func (s *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	if r.URL.RawQuery != "" || r.URL.ForceQuery || r.URL.RawPath != "" {
		fail(w, http.StatusUnauthorized)
		return
	}
	if strings.HasPrefix(r.URL.Path, "/lens/") || strings.HasPrefix(r.URL.Path, "/slides/") {
		s.board.web(w, r)
		return
	}
	// A few versions of the glasses client use Access-Token. Never accept
	// phone credentials that way, or merge conflicting credential headers.
	headers := r.Header.Values("Authorization")
	legacy := r.Header.Values("Access-Token")
	if len(headers)+len(legacy) != 1 {
		fail(w, http.StatusUnauthorized)
		return
	}
	auth := []byte(r.Header.Get("Authorization"))
	phone := subtle.ConstantTimeCompare(auth, []byte("Bearer "+s.config.PhoneToken)) == 1
	glasses := subtle.ConstantTimeCompare(auth, []byte("Bearer "+s.config.GlassesToken)) == 1
	if len(legacy) == 1 {
		glasses = subtle.ConstantTimeCompare([]byte(legacy[0]), []byte(s.config.GlassesToken)) == 1
	}
	if !phone && !glasses {
		fail(w, http.StatusUnauthorized)
		return
	}
	switch r.URL.Path {
	case "/v1/models":
		if r.Method != http.MethodGet {
			fail(w, 405)
			return
		}
		models := map[string]any{"object": "list", "data": []map[string]string{{"id": "openclaw", "object": "model"}}}
		if phone {
			models["clawlens"] = map[string]int{"voiceReader": 1, "board": 1}
			if len(s.config.Advisors) > 0 {
				models["clawlens"].(map[string]int)["advisors"] = 1
			}
		}
		respond(w, http.StatusOK, models)
	case "/v1/advisors", "/v1/advisors/ask", "/v1/advisors/reply", "/v1/advisors/clear":
		if !phone {
			fail(w, 403)
			return
		}
		s.advisorRequest(w, r)
	case "/v1/board", "/v1/board/control", "/v1/board/relink":
		if !phone {
			fail(w, 403)
			return
		}
		s.board.phone(w, r)
	case "/v1/reading":
		if !phone {
			fail(w, 403)
			return
		}
		switch r.Method {
		case http.MethodGet:
			respond(w, http.StatusOK, s.reader.position())
		case http.MethodPut:
			var input struct {
				Pages []string `json:"pages"`
			}
			if !readJSON(w, r, 512*1024, &input) {
				return
			}
			status, ok := s.reader.start(input.Pages, time.Hour)
			if !ok {
				fail(w, 400)
				return
			}
			respond(w, 200, status)
		case http.MethodDelete:
			s.reader.clear()
			respond(w, 200, map[string]int{"pages": 0})
		default:
			fail(w, 405)
		}
	case chatRoute, "/", "/v1", "/v1/", "/chat/completions":
		if r.URL.Path != chatRoute && !glasses {
			fail(w, 403)
			return
		}
		if r.Method != http.MethodPost {
			fail(w, 405)
			return
		}
		s.chat(w, r, phone)
	default:
		fail(w, 404)
	}
}

type message struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}

type completion struct {
	Choices []struct {
		Message message `json:"message"`
	} `json:"choices"`
}

var thread = regexp.MustCompile(`^clawlens-[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

// Accept one current user utterance only. Some clients wrap the words in
// text parts. Refuse media, tool results, instructions and ambiguous turns.
func utterance(raw json.RawMessage, phone bool) (string, bool) {
	var text string
	if json.Unmarshal(raw, &text) == nil {
		return text, true
	}
	if phone {
		return "", false
	}
	var parts []struct {
		Type string `json:"type"`
		Text string `json:"text"`
	}
	if json.Unmarshal(raw, &parts) != nil || len(parts) < 1 || len(parts) > 64 {
		return "", false
	}
	var words []string
	for _, part := range parts {
		if (part.Type != "text" && part.Type != "") || strings.TrimSpace(part.Text) == "" {
			return "", false
		}
		words = append(words, part.Text)
	}
	return strings.Join(words, " "), true
}

func (s *Handler) chat(w http.ResponseWriter, r *http.Request, phone bool) {
	var input struct {
		Messages []struct {
			Role    string          `json:"role"`
			Content json.RawMessage `json:"content"`
		} `json:"messages"`
		Model  string `json:"model"`
		User   string `json:"user"`
		Stream bool   `json:"stream"`
	}
	if !readJSON(w, r, 64*1024, &input) {
		return
	}
	if input.Stream || len(input.Messages) != 1 || input.Messages[0].Role != "user" {
		fail(w, 400)
		return
	}
	prompt, ok := utterance(input.Messages[0].Content, phone)
	if !ok || strings.TrimSpace(prompt) == "" || len(prompt) > 8000 {
		fail(w, 400)
		return
	}
	user := s.glassesSession
	if phone {
		if !thread.MatchString(input.User) || (input.Model != "" && input.Model != "openclaw" && input.Model != "openclaw/"+s.config.Agent) {
			fail(w, 400)
			return
		}
		user = input.User
	} else if reply, handled := s.localCommand(prompt); handled {
		answer(w, reply)
		return
	}
	// Rebuild the entire request. Do not pass caller-selected models, agents,
	// tools, role overrides, headers or session keys to the gateway.
	select {
	case s.busy <- struct{}{}:
		defer func() { <-s.busy }()
	default:
		fail(w, http.StatusTooManyRequests)
		return
	}
	reply, err := s.forward(r.Context(), s.config.Agent, user, prompt)
	if err != nil {
		fail(w, http.StatusBadGateway)
		return
	}
	answer(w, reply)
}

func answer(w http.ResponseWriter, content string) {
	respond(w, 200, map[string]any{
		"id":      "chatcmpl-" + randomValue()[:24],
		"created": time.Now().Unix(),
		"model":   "openclaw",
		"object":  "chat.completion",
		"choices": []map[string]any{{"index": 0, "message": message{Role: "assistant", Content: content}, "finish_reason": "stop"}},
	})
}

func (s *Handler) forward(ctx context.Context, agent, user, prompt string) (string, error) {
	upstream := errors.New("gateway unavailable")
	data, err := json.Marshal(map[string]any{
		"model":    "openclaw/" + agent,
		"user":     user,
		"messages": []message{{Role: "user", Content: prompt}},
		"stream":   false,
	})
	if err != nil {
		return "", upstream
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.config.Gateway+chatRoute, bytes.NewReader(data))
	if err != nil {
		return "", upstream
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+s.config.GatewayToken)
	client := s.client
	if agent != s.config.Agent {
		client = &http.Client{Timeout: 115 * time.Second, Transport: s.client.Transport, CheckRedirect: s.client.CheckRedirect}
	}
	response, err := client.Do(req)
	if err != nil {
		return "", upstream
	}
	defer response.Body.Close()
	if response.StatusCode != 200 {
		return "", upstream
	}
	const max = 256 * 1024
	raw, err := io.ReadAll(io.LimitReader(response.Body, max+1))
	var result completion
	if err != nil || len(raw) > max || json.Unmarshal(raw, &result) != nil || len(result.Choices) == 0 {
		return "", upstream
	}
	content := strings.TrimSpace(result.Choices[0].Message.Content)
	if content == "" {
		return "", upstream
	}
	return content, nil
}
