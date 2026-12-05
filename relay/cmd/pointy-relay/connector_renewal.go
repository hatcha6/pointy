package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/pem"
	"log/slog"
	"net/url"
	"strings"
	"sync/atomic"
	"time"

	"pointy/relay/internal/control"
	"pointy/relay/internal/security"
)

const (
	// defaultConnectorRenewalCheck is how often a running connector looks at
	// its certificate's expiry.
	defaultConnectorRenewalCheck = time.Hour
	// defaultConnectorRenewalRetry is how soon a renewal that failed is tried
	// again. The backend is on the shop's own LAN, so this is cheap.
	defaultConnectorRenewalRetry = 15 * time.Minute
)

// liveTLSConfig is the connector's TLS configuration, swapped whole when the
// certificate is renewed. Each dial reads it, so the next tunnel uses the new
// certificate while the open one carries on untouched.
type liveTLSConfig struct {
	current atomic.Pointer[tls.Config]
}

func newLiveTLSConfig(config *tls.Config) *liveTLSConfig {
	live := &liveTLSConfig{}
	live.current.Store(config)
	return live
}

func (l *liveTLSConfig) Get() *tls.Config  { return l.current.Load() }
func (l *liveTLSConfig) Set(c *tls.Config) { l.current.Store(c) }

// connectorCertRenewer renews the connector's client certificate while it
// runs. Before it, a connector renewed only when it started, so one that ran
// for its certificate's whole 90 days was turned away by the relay at expiry
// and stayed out until someone restarted it.
type connectorCertRenewer struct {
	// Window is how long before expiry renewal starts.
	Window time.Duration
	// ExpiresAt is the current certificate's expiry; nil means unknown, and
	// nothing is renewed.
	ExpiresAt func() *time.Time
	// Renew obtains and installs a new certificate.
	Renew  func(ctx context.Context) error
	Check  time.Duration
	Retry  time.Duration
	Now    func() time.Time
	Logger *slog.Logger
}

// Run checks now and then every Check (every Retry after a failure) until
// ctx ends.
func (r connectorCertRenewer) Run(ctx context.Context) {
	for {
		wait := r.check()
		if r.RenewIfDue(ctx) != nil {
			wait = r.retry()
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(wait):
		}
	}
}

// RenewIfDue renews when the certificate is inside the window or already
// expired, and answers the renewal's error.
func (r connectorCertRenewer) RenewIfDue(ctx context.Context) error {
	expiresAt := r.ExpiresAt()
	if !control.ConnectorCertificateRotationDue(expiresAt, r.now(), r.Window) {
		return nil
	}
	if err := r.Renew(ctx); err != nil {
		r.logger().Warn("connector certificate renewal failed; will retry",
			"expires_at", expiresAt, "retry_in", r.retry().String(), "error", err)
		return err
	}
	r.logger().Info("connector certificate renewed while running",
		"previous_expires_at", expiresAt, "expires_at", r.ExpiresAt())
	return nil
}

func (r connectorCertRenewer) check() time.Duration {
	if r.Check > 0 {
		return r.Check
	}
	return defaultConnectorRenewalCheck
}

func (r connectorCertRenewer) retry() time.Duration {
	if r.Retry > 0 {
		return r.Retry
	}
	return defaultConnectorRenewalRetry
}

func (r connectorCertRenewer) now() time.Time {
	if r.Now != nil {
		return r.Now().UTC()
	}
	return time.Now().UTC()
}

func (r connectorCertRenewer) logger() *slog.Logger {
	if r.Logger != nil {
		return r.Logger
	}
	return slog.Default()
}

// certificateNotAfter reads a PEM certificate's expiry, for state saved by a
// connector that did not record it.
func certificateNotAfter(certificatePEM string) *time.Time {
	block, _ := pem.Decode([]byte(certificatePEM))
	if block == nil {
		return nil
	}
	certificate, err := x509.ParseCertificate(block.Bytes)
	if err != nil {
		return nil
	}
	notAfter := certificate.NotAfter.UTC()
	return &notAfter
}

// connectorRenewalRequest is what a running connector knows when it renews.
type connectorRenewalRequest struct {
	BackendURL     *url.URL
	ConfigURL      string
	SetupToken     string
	ConnectorToken string
	CAFile         string
	// CAPEM and ServerName are the ones in use, kept when the backend's
	// answer leaves them out.
	CAPEM      string
	ServerName string
}

// renewedConnectorCertificate is a new key and certificate, and the TLS
// configuration that uses them.
type renewedConnectorCertificate struct {
	TLS              *tls.Config
	CertificatePEM   string
	PrivateKeyPEM    string
	CACertificatePEM string
	ServerName       string
	ExpiresAt        *time.Time
}

// renewConnectorCertificate makes a new key, has the shop's backend get it
// signed by the relay (the same call a starting connector makes), and builds
// the TLS configuration for the next tunnel. The connector token is what
// authenticates it, so an expired certificate renews like a valid one.
func renewConnectorCertificate(ctx context.Context, request connectorRenewalRequest) (renewedConnectorCertificate, error) {
	csr, err := security.GenerateClientCertificateRequest("pointy-connector")
	if err != nil {
		return renewedConnectorCertificate{}, err
	}
	bootstrap, err := fetchBackendConnectorConfig(
		ctx, request.BackendURL, request.ConfigURL, request.SetupToken, request.ConnectorToken, csr.CSRPem,
	)
	if err != nil {
		return renewedConnectorCertificate{}, err
	}
	renewed := renewedConnectorCertificate{
		CertificatePEM:   bootstrap.ConnectorCertificatePEM,
		PrivateKeyPEM:    csr.PrivateKeyPEM,
		CACertificatePEM: request.CAPEM,
		ServerName:       request.ServerName,
		ExpiresAt:        bootstrap.ConnectorCertificateExpiresAt,
	}
	if strings.TrimSpace(bootstrap.ConnectorCACertificatePEM) != "" {
		renewed.CACertificatePEM = bootstrap.ConnectorCACertificatePEM
	}
	if strings.TrimSpace(bootstrap.TLSServerName) != "" {
		renewed.ServerName = strings.TrimSpace(bootstrap.TLSServerName)
	}
	if renewed.ExpiresAt == nil {
		renewed.ExpiresAt = certificateNotAfter(renewed.CertificatePEM)
	}
	renewed.TLS, err = security.ClientTLSConfig(security.ClientTLSOptions{
		CAFile:     request.CAFile,
		CAPEM:      renewed.CACertificatePEM,
		CertPEM:    renewed.CertificatePEM,
		KeyPEM:     renewed.PrivateKeyPEM,
		ServerName: renewed.ServerName,
	})
	if err != nil {
		return renewedConnectorCertificate{}, err
	}
	return renewed, nil
}
