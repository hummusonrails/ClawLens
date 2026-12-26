package bridge

import (
	"fmt"
	"strings"
	"sync"
	"time"
)

type reader struct {
	mu         sync.Mutex
	expire     *time.Timer
	deadline   time.Time
	pages      []string
	index      int
	selection  string
	generation uint64
}

type progress struct {
	Selection string `json:"selection,omitempty"`
	Pages     int    `json:"pages"`
	Index     int    `json:"index"`
}

func (r *reader) start(pages []string, lifespan time.Duration) (progress, bool) {
	if len(pages) == 0 || len(pages) > 500 {
		return progress{}, false
	}
	for _, page := range pages {
		if strings.TrimSpace(page) == "" || len(page) > 4096 {
			return progress{}, false
		}
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	r.drop()
	r.pages = pages
	r.selection = randomValue()
	r.deadline = time.Now().Add(lifespan)
	ticket := r.generation
	r.expire = time.AfterFunc(lifespan, func() {
		r.mu.Lock()
		defer r.mu.Unlock()
		if ticket == r.generation {
			r.drop()
		}
	})
	return progress{Selection: r.selection, Pages: len(r.pages)}, true
}

// Position is phone-only. Do not echo any text, title or information about the source.
func (r *reader) position() progress {
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(r.pages) > 0 && !time.Now().Before(r.deadline) {
		r.drop()
	}
	return progress{Selection: r.selection, Pages: len(r.pages), Index: r.index}
}

func (r *reader) clear() {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.drop()
}

func (r *reader) drop() {
	r.generation++
	if r.expire != nil {
		r.expire.Stop()
		r.expire = nil
	}
	r.pages = nil
	r.index = 0
	r.selection = ""
	r.deadline = time.Time{}
}

func (r *reader) command(prompt string) (string, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(r.pages) > 0 && !time.Now().Before(r.deadline) {
		r.drop()
	}
	command := strings.Trim(strings.ToLower(strings.TrimSpace(prompt)), " .,!?")
	if len(r.pages) == 0 {
		switch command {
		case "read page", "next page", "previous page", "repeat page", "end reading":
			return "No reading is open. Start one in ClawLens.", true
		}
		return "", false
	}
	switch command {
	case "read", "read page", "repeat", "repeat page", "current page":
	case "next", "next page", "go forward":
		if r.index+1 < len(r.pages) {
			r.index++
		}
	case "previous", "previous page", "back", "go back":
		if r.index > 0 {
			r.index--
		}
	case "end reading", "close book", "stop reading":
		r.drop()
		return "Reading cleared. You can ask OpenClaw a question.", true
	default:
		return "Reading mode. Say read page, next page, previous page or end reading.", true
	}
	return fmt.Sprintf("%d/%d  %s", r.index+1, len(r.pages), r.pages[r.index]), true
}
