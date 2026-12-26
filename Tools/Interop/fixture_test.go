// Copied into a throwaway bridge build by Tools/Interop.py. No persistent keys,
// network listeners outside loopback, production config, or real OpenClaw data.
package bridge

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func temporaryCertificate(t *testing.T) tls.Certificate {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now()
	ca := &x509.Certificate{
		SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "ClawLens disposable simulator"},
		NotBefore: now.Add(-time.Minute), NotAfter: now.Add(30 * time.Minute),
		IsCA: true, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageCertSign,
		PermittedIPRanges:           []*net.IPNet{{IP: net.IPv4(127, 0, 0, 1), Mask: net.CIDRMask(32, 32)}},
		PermittedDNSDomainsCritical: true,
	}
	root, err := x509.CreateCertificate(rand.Reader, ca, ca, key.Public(), key)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile("simulator.cer", root, 0600); err != nil {
		t.Fatal(err)
	}
	leafKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	leaf := &x509.Certificate{
		SerialNumber: big.NewInt(2), Subject: pkix.Name{CommonName: "127.0.0.1"},
		NotBefore: ca.NotBefore, NotAfter: ca.NotAfter, IPAddresses: []net.IP{net.IPv4(127, 0, 0, 1)},
		KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		BasicConstraintsValid: true,
	}
	der, err := x509.CreateCertificate(rand.Reader, leaf, ca, leafKey.Public(), key)
	if err != nil {
		t.Fatal(err)
	}
	return tls.Certificate{Certificate: [][]byte{der, root}, PrivateKey: leafKey}
}

func TestLocalInterop(t *testing.T) {
	cfg := Config{Agent: "reader", GatewayToken: randomValue(), PhoneToken: randomValue(), GlassesToken: randomValue()}
	cfg.Advisors = []Advisor{{ID: "editor", Agent: "reviewer", Voice: true}}
	var upstream atomic.Int32
	var followed atomic.Bool
	agent := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Model, User string
			Messages    []message
		}
		if r.Method != "POST" || r.URL.Path != chatRoute || r.Header.Get("Authorization") != "Bearer "+cfg.GatewayToken ||
			json.NewDecoder(r.Body).Decode(&body) != nil || len(body.Messages) != 1 {
			fail(w, 400)
			return
		}
		upstream.Add(1)
		switch {
		case body.Model == "openclaw/reader" && thread.MatchString(body.User) && body.Messages[0].Content == "Phone question":
			answer(w, "Phone reply")
		case body.Model == "openclaw/reader" && strings.HasPrefix(body.User, "glasses-") && body.Messages[0].Content == "Glasses question":
			answer(w, "Glasses reply")
		case body.Model == "openclaw/reviewer" && strings.HasPrefix(body.User, "advisor-") && body.Messages[0].Content == "One more view":
			answer(w, "Second reply")
		default:
			fail(w, 400)
		}
	}))
	defer agent.Close()
	cfg.Gateway = agent.URL
	if err := cfg.validate(); err != nil {
		t.Fatal(err)
	}
	bridge := newServer(cfg)
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/moved/v1/models":
			http.Redirect(w, r, "/never", http.StatusTemporaryRedirect)
		case "/never":
			followed.Store(true)
			fail(w, 403)
		case "/excess/v1/models":
			w.WriteHeader(200)
			w.(http.Flusher).Flush()
			_, _ = w.Write([]byte(strings.Repeat("a", 512*1024+1)))
		default:
			bridge.ServeHTTP(w, r)
		}
	})
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	service := &http.Server{Handler: handler, ReadHeaderTimeout: 5 * time.Second}
	secure := tls.NewListener(listener, &tls.Config{MinVersion: tls.VersionTLS12,
		Certificates: []tls.Certificate{temporaryCertificate(t)}})
	defer service.Close()
	go func() { _ = service.Serve(secure) }()
	data, err := json.Marshal(map[string]any{"port": listener.Addr().(*net.TCPAddr).Port, "phone": cfg.PhoneToken, "glasses": cfg.GlassesToken})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile("ready.tmp", data, 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename("ready.tmp", "ready.json"); err != nil {
		t.Fatal(err)
	}
	for {
		if _, err := os.Stat("done"); err == nil {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	if followed.Load() || upstream.Load() != 3 || bridge.reader.position().Pages != 0 {
		t.Fatal("unexpected redirect, upstream call count or retained reading")
	}
}
