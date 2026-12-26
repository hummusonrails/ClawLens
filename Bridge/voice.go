package bridge

import (
	"fmt"
	"strings"
	"time"
	"unicode/utf8"
)

// Voice is opt-in per destination. The spoken name is matched against the
// configured IDs, never interpreted as an address, tool name or agent ID.
type voiceInput struct {
	id, mode, question, previous string
	follow                       bool
	page                         int
	expires                      time.Time
}

func (q *consultations) setVoice(input voiceInput) {
	if q.voiceExpiry != nil {
		q.voiceExpiry.Stop()
		q.voiceExpiry = nil
	}
	if input.id != "" {
		input.expires = time.Now().Add(3 * time.Minute)
		ticket := input.expires
		q.voiceExpiry = time.AfterFunc(3*time.Minute, func() {
			q.mu.Lock()
			defer q.mu.Unlock()
			if q.input.expires == ticket {
				q.input = voiceInput{}
				q.voiceExpiry = nil
			}
		})
	}
	q.input = input
}

func (q *consultations) voice() voiceInput {
	q.mu.Lock()
	defer q.mu.Unlock()
	if !time.Now().Before(q.input.expires) {
		q.input = voiceInput{}
	}
	return q.input
}

func (s *Handler) localCommand(prompt string) (string, bool) {
	s.voiceGate.Lock()
	defer s.voiceGate.Unlock()
	if s.inbox.voice().id != "" {
		if reply, ok := s.secondaryVoice(prompt); ok {
			return reply, true
		}
		return "Second agent session ended. Nothing sent.", true
	}
	if reply, ok := s.reader.command(prompt); ok {
		return reply, true
	}
	if reply, ok := s.board.command(prompt); ok {
		return reply, true
	}
	return s.secondaryVoice(prompt)
}

func chunks(value string) []string {
	var cards []string
	runes := []rune(strings.Join(strings.Fields(value), " "))
	for len(runes) > 0 {
		n := min(125, len(runes))
		if n < len(runes) {
			for j := n; j > 60; j-- {
				if runes[j] == ' ' {
					n = j
					break
				}
			}
		}
		cards = append(cards, strings.TrimSpace(string(runes[:n])))
		runes = runes[n:]
	}
	return cards
}

func (s *Handler) secondaryVoice(prompt string) (string, bool) {
	q := &s.inbox
	q.mu.Lock()
	defer q.mu.Unlock()
	if !time.Now().Before(q.input.expires) {
		q.setVoice(voiceInput{})
	}
	input := q.input
	cmd := strings.Trim(strings.ToLower(strings.TrimSpace(prompt)), " .,!?:")
	if input.id == "" {
		for _, a := range s.config.Advisors {
			if strings.HasPrefix(cmd, "ask "+a.ID+" ") || strings.HasPrefix(cmd, "ask "+a.ID+",") || strings.HasPrefix(cmd, "ask "+a.ID+":") {
				return "Say ask " + a.ID + " on its own, then wait to dictate. Nothing sent.", true
			}
			if cmd == "ask "+a.ID || cmd == "last reply from "+a.ID || cmd == "follow up with "+a.ID {
				if !a.Voice {
					return "This second agent is available on your iPhone only.", true
				}
				input.id = a.ID
				if cmd == "ask "+a.ID {
					cmd = "new question"
				}
				if cmd == "last reply from "+a.ID {
					cmd = "last reply"
				}
				if cmd == "follow up with "+a.ID {
					cmd = "follow up"
				}
				break
			}
		}
		if input.id == "" {
			if cmd == "send question" || cmd == "confirm question" || cmd == "leave agent" {
				return "There is no question in review. Nothing sent.", true
			}
			return "", false
		}
	}
	a, ok := s.findAdvisor(input.id)
	if !ok || !a.Voice {
		return "Unavailable. Nothing sent.", true
	}
	if cmd == "cancel" || cmd == "leave agent" || cmd == "exit agent" {
		q.setVoice(voiceInput{})
		return "Second agent closed.", true
	}
	var last consultReply
	if c := q.current(a.ID); c != nil {
		last = c.consultReply
	}
	if input.mode == "capture" {
		text := strings.TrimSpace(prompt)
		if utf8.RuneCountInString(text) > 1400 || text == "" {
			return "Keep your question under 1,400 characters. Say it again or cancel.", true
		}
		input.mode, input.question, input.page = "review", text, 0
		cmd = "review"
	}
	if input.mode == "review" {
		parts := chunks(input.question)
		switch cmd {
		case "send question":
			if input.page+1 == len(parts) {
				q.setVoice(voiceInput{})
				update := consultRequest{ID: a.ID, Previous: input.previous, FollowUp: input.follow, Question: input.question}
				_, code := s.submitLocked(a, update)
				if code != 0 {
					return "Conversation changed. Nothing sent. Check your last reply first.", true
				}
				return "Checking with " + a.ID + ". Say last reply from " + a.ID + " in a moment.", true
			}
		case "next", "continue":
			input.page = min(input.page+1, len(parts)-1)
		case "previous", "back":
			input.page = max(0, input.page-1)
		}
		q.setVoice(input)
		hint := "Say next or cancel"
		if input.page+1 == len(parts) {
			hint = "Say send question or cancel"
		}
		return fmt.Sprintf("To %s · %d/%d · %s · %s", a.ID, input.page+1, len(parts), parts[input.page], hint), true
	}
	switch cmd {
	case "new question", "follow up":
		if last.State == "waiting" || last.State == "sending" {
			return "Still waiting. Say last reply from " + a.ID + " in a moment.", true
		}
		if cmd == "follow up" && last.State != "answered" {
			return "No answer yet. Start a new question first.", true
		}
		q.setVoice(voiceInput{id: a.ID, mode: "capture", previous: last.Receipt, follow: cmd == "follow up"})
		return "Speak your question for " + a.ID + ". You will review it before sending. Say cancel to exit.", true
	case "last reply", "next", "previous", "back", "repeat":
		if last.State != "answered" {
			q.setVoice(voiceInput{})
			switch last.State {
			case "waiting", "sending":
				s.checkLocked(a)
				return "Waiting. Say last reply from " + a.ID + " again in a moment.", true
			case "paused":
				return "That agent is paused. Nothing sent.", true
			case "":
				return "No recent question for " + a.ID + ".", true
			default:
				return "Delivery is uncertain. Check the original conversation before trying again.", true
			}
		}
		if input.previous != last.Receipt {
			input.page = 0
		}
		parts := chunks(last.Answer)
		if cmd == "next" {
			input.page = min(input.page+1, len(parts)-1)
		}
		if cmd == "previous" || cmd == "back" {
			input.page = max(0, input.page-1)
		}
		input.mode, input.previous = "read", last.Receipt
		q.setVoice(input)
		return fmt.Sprintf("%s · %d/%d · %s · Next, follow up or leave agent", a.ID, input.page+1, len(parts), parts[input.page]), true
	}
	return "Say next, previous, follow up, new question or leave agent.", true
}
