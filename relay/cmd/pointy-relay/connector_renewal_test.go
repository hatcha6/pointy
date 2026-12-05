package main

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
	"time"

	"pointy/relay/internal/security"
)

func TestConnectorCertRenewerRenewsOnlyWhenDue(t *testing.T) {
	now := time.Date(2026, 12, 4, 12, 0, 0, 0, time.UTC)
	at := func(d time.Duration) *time.Time { value := now.Add(d); return &value }
	cases := []struct {
		name      string
		expiresAt *time.Time
		wantRenew bool
	}{
		{"weeks before the window", at(40 * 24 * time.Hour), false},
		{"inside the window", at(10 * 24 * time.Hour), true},
		{"already expired", at(-48 * time.Hour), true},
		{"expiry unknown", nil, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			renewed := false
			renewer := connectorCertRenewer{
				Window:    14 * 24 * time.Hour,
				Now:       func() time.Time { return now },
				ExpiresAt: func() *time.Time { return c.expiresAt },
				Renew:     func(context.Context) error { renewed = true; return nil },
			}
			if err := renewer.RenewIfDue(context.Background()); err != nil {
				t.Fatal(err)
			}
			if renewed != c.wantRenew {
				t.Fatalf("renewed = %v, want %v", renewed, c.wantRenew)
			}
		})
	}

	failure := errors.New("backend unreachable")
	renewer := connectorCertRenewer{
		Window:    14 * 24 * time.Hour,
		Now:       func() time.Time { return now },
		ExpiresAt: func() *time.Time { return at(-time.Hour) },
		Renew:     func(context.Context) error { return failure },
	}
	if err := renewer.RenewIfDue(context.Background()); !errors.Is(err, failure) {
		t.Fatalf("expected the failure reported so Run retries sooner, got %v", err)
	}
}

// The case that took a shop off the relay: a connector that had run past its
// certificate's expiry is turned away, renews without restarting, and the
// next dial gets through.
func TestRunningConnectorRenewsAnExpiredCertificateAndRedials(t *testing.T) {
	now := time.Now().UTC()
	caPEM, err := security.GenerateCertificateAuthority("test connector CA", 365*24*time.Hour, now.Add(-24*time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	ca, err := security.LoadCertificateAuthorityPEM(caPEM.CertificatePEM, caPEM.PrivateKeyPEM)
	if err != nil {
		t.Fatal(err)
	}
	relayAddress := startMutualTLSRelay(t, ca, caPEM.CertificatePEM, now)

	// A certificate that expired an hour ago.
	oldKey, err := security.GenerateClientCertificateRequest("pointy-connector")
	if err != nil {
		t.Fatal(err)
	}
	old, err := ca.IssueClientCertificateFromCSR(oldKey.CSRPem, "pointy-connector", time.Hour, now.Add(-2*time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	initial, err := security.ClientTLSConfig(security.ClientTLSOptions{
		CAPEM: caPEM.CertificatePEM, CertPEM: old.CertificatePEM, KeyPEM: oldKey.PrivateKeyPEM, ServerName: "relay.test",
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := dialRelay(relayAddress, initial); err == nil {
		t.Fatal("the relay must turn an expired certificate away")
	}

	// The shop's backend signs a fresh CSR for a connector that shows its
	// token, as relay_views.RelayConnectorConfigView does.
	backend := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/relay/connector-config/" || r.Header.Get("X-Pointy-Connector-Token") != "connector-token" {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		var body struct {
			CSRPEM string `json:"csr_pem"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		issued, err := ca.IssueClientCertificateFromCSR(body.CSRPEM, "pointy-connector", 90*24*time.Hour, time.Now().UTC())
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{
			"installation_id":                  "installation-1",
			"connector_token":                  "connector-token",
			"connector_certificate_pem":        issued.CertificatePEM,
			"connector_ca_certificate_pem":     issued.CACertificatePEM,
			"connector_certificate_expires_at": issued.ExpiresAt,
		})
	}))
	defer backend.Close()
	backendURL, _ := url.Parse(backend.URL)

	live := newLiveTLSConfig(initial)
	expiresAt := &old.ExpiresAt
	renewer := connectorCertRenewer{
		Window:    14 * 24 * time.Hour,
		ExpiresAt: func() *time.Time { return expiresAt },
		Renew: func(ctx context.Context) error {
			renewed, err := renewConnectorCertificate(ctx, connectorRenewalRequest{
				BackendURL:     backendURL,
				ConnectorToken: "connector-token",
				CAPEM:          caPEM.CertificatePEM,
				ServerName:     "relay.test",
			})
			if err != nil {
				return err
			}
			expiresAt = renewed.ExpiresAt
			live.Set(renewed.TLS)
			return nil
		},
	}
	if err := renewer.RenewIfDue(context.Background()); err != nil {
		t.Fatalf("renewal failed: %v", err)
	}
	if expiresAt == nil || time.Until(*expiresAt) < 80*24*time.Hour {
		t.Fatalf("expected a fresh 90-day certificate, expires %v", expiresAt)
	}
	if err := dialRelay(relayAddress, live.Get()); err != nil {
		t.Fatalf("the next dial must get through on the renewed certificate: %v", err)
	}
	// And nothing more is due.
	renewer.Renew = func(context.Context) error { t.Fatal("renewed again"); return nil }
	_ = renewer.RenewIfDue(context.Background())
}

// startMutualTLSRelay listens like the relay's connector listener: it
// requires a client certificate from the connector CA, and answers "ok" to a
// connector it accepts.
func startMutualTLSRelay(t *testing.T, ca *security.CertificateAuthority, caPEM string, now time.Time) string {
	t.Helper()
	server, err := ca.IssueServerCertificate("relay.test", []string{"relay.test", "127.0.0.1"}, 24*time.Hour, now.Add(-time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	config, err := security.ServerTLSConfig(security.ServerTLSOptions{
		CertPEM: server.CertificatePEM, KeyPEM: server.PrivateKeyPEM, ClientCAPEM: caPEM, RequireClientCA: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	listener, err := tls.Listen("tcp", "127.0.0.1:0", config)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = listener.Close() })
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			go func(conn net.Conn) {
				defer conn.Close()
				_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
				if err := conn.(*tls.Conn).Handshake(); err != nil {
					return
				}
				_, _ = conn.Write([]byte("ok"))
			}(conn)
		}
	}()
	return listener.Addr().String()
}

// dialRelay opens a tunnel connection and reads the relay's answer: with TLS
// 1.3 a rejected client certificate surfaces on the first read, not the
// handshake.
func dialRelay(address string, config *tls.Config) error {
	conn, err := tls.DialWithDialer(&net.Dialer{Timeout: 5 * time.Second}, "tcp", address, config)
	if err != nil {
		return err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
	answer := make([]byte, 2)
	if _, err := io.ReadFull(conn, answer); err != nil {
		return err
	}
	if string(answer) != "ok" {
		return errors.New("unexpected answer " + string(answer))
	}
	return nil
}
