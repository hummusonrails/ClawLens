// Package bridge connects one phone and glasses to a dedicated OpenClaw agent.
package bridge

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/url"
	"os"
	"regexp"
	"strconv"
	"strings"
)

const chatRoute = "/v1/chat/completions"

// Config contains private credentials for a single device pair.
type Config struct {
	Gateway      string
	Agent        string
	GatewayToken string
	PhoneToken   string
	GlassesToken string
	Advisors     []Advisor `json:",omitempty"`
}

func (c Config) validate() error {
	url, err := url.Parse(c.Gateway)
	if err != nil || url.Scheme != "http" || url.Hostname() != "127.0.0.1" ||
		url.User != nil || url.Path != "" || url.RawQuery != "" || url.Fragment != "" ||
		url.ForceQuery || strings.ContainsAny(c.Gateway, "?#") {
		return errors.New("gateway must be the loopback HTTP origin of your local OpenClaw instance")
	}
	port, err := strconv.Atoi(url.Port())
	if err != nil || port < 1 || port > 65535 {
		return errors.New("invalid local gateway port")
	}
	if !regexp.MustCompile(`^[a-zA-Z0-9_-]{1,64}$`).MatchString(c.Agent) {
		return errors.New("provide a dedicated OpenClaw agent ID")
	}
	if !validAdvisors(c) {
		return errors.New("check secondary agent IDs, voice access and local routes")
	}
	seen := make(map[string]bool)
	for _, token := range []string{c.GatewayToken, c.PhoneToken, c.GlassesToken} {
		if len(token) < 32 || len(token) > 256 || seen[token] || strings.IndexFunc(token, func(r rune) bool {
			return r < 33 || r > 126
		}) >= 0 {
			return errors.New("use three distinct high-entropy tokens of 32–256 printable ASCII characters")
		}
		seen[token] = true
	}
	return nil
}

// LoadConfig rejects unknown fields and readable-by-others files.
func LoadConfig(file string) (Config, error) {
	var c Config
	f, err := os.Open(file)
	if err != nil {
		return c, errors.New("cannot open configuration file")
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil || info.Mode().Perm()&0077 != 0 || !info.Mode().IsRegular() || info.Size() > 8192 {
		return c, errors.New("use a small, private regular file with mode 0600")
	}
	dec := json.NewDecoder(f)
	dec.DisallowUnknownFields()
	if dec.Decode(&c) != nil || dec.Decode(new(any)) != io.EOF {
		return c, errors.New("invalid configuration JSON")
	}
	return c, c.validate()
}

func randomValue() string {
	var raw [32]byte
	rand.Read(raw[:])
	return hex.EncodeToString(raw[:])
}

// Initialize creates a new template with separate random device credentials.
func Initialize(path string) error {
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return errors.New("choose a new configuration file outside the repository")
	}
	enc := json.NewEncoder(f)
	enc.SetIndent("", "  ")
	err = enc.Encode(Config{Gateway: "http://127.0.0.1:18789", PhoneToken: randomValue(), GlassesToken: randomValue()})
	if closeErr := f.Close(); err != nil || closeErr != nil {
		return errors.New("could not save configuration")
	}
	return nil
}
