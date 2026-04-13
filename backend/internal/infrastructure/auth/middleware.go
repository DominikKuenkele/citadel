package auth

import (
	"context"
	"fmt"
	"log/slog"
	"net/http"
	"strings"

	gooidc "github.com/coreos/go-oidc/v3/oidc"

	"github.com/dominikkuenkele/citadel/backend/internal/application/userctx"
)

type Middleware struct {
	verifier *gooidc.IDTokenVerifier
}

// NewDisabled returns a middleware that skips token verification and injects a
// fixed dev user ID. Only use this when AUTH_DISABLED=true.
func NewDisabled() *Middleware {
	slog.Warn("auth: OIDC disabled — all requests treated as authenticated (dev mode only)")
	return &Middleware{}
}

func New(ctx context.Context, issuer, discoveryURL, clientID string) (*Middleware, error) {
	if issuer == "" {
		return nil, fmt.Errorf("OIDC_ISSUER is required")
	}
	if clientID == "" {
		return nil, fmt.Errorf("OIDC_CLIENT_ID is required")
	}

	// When running inside Docker, the backend cannot reach the public issuer URL.
	// discoveryURL may differ from issuer (e.g. http://authentik-server:9000/...).
	// InsecureIssuerURLContext tells go-oidc not to enforce that the discovered
	// issuer matches discoveryURL — the token's iss claim is still validated
	// against the issuer returned by Authentik's discovery document.
	if discoveryURL != issuer {
		ctx = gooidc.InsecureIssuerURLContext(ctx, issuer)
	}

	provider, err := gooidc.NewProvider(ctx, discoveryURL)
	if err != nil {
		return nil, err
	}

	verifier := provider.Verifier(&gooidc.Config{
		ClientID: clientID,
	})

	slog.Info("OIDC auth enabled", "issuer", issuer, "discovery_url", discoveryURL)
	return &Middleware{verifier: verifier}, nil
}

func (m *Middleware) Handler(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if m.verifier == nil {
			// Auth disabled: inject a fixed dev user and pass through.
			ctx := userctx.WithUserID(r.Context(), "dev-user")
			next.ServeHTTP(w, r.WithContext(ctx))
			return
		}

		rawToken := bearerToken(r)
		if rawToken == "" {
			http.Error(w, "Unauthorized", http.StatusUnauthorized)
			return
		}

		token, err := m.verifier.Verify(r.Context(), rawToken)
		if err != nil {
			slog.Debug("OIDC token verification failed", "err", err)
			http.Error(w, "Unauthorized", http.StatusUnauthorized)
			return
		}

		ctx := userctx.WithUserID(r.Context(), token.Subject)
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

func bearerToken(r *http.Request) string {
	v := r.Header.Get("Authorization")
	if after, ok := strings.CutPrefix(v, "Bearer "); ok {
		return strings.TrimSpace(after)
	}
	return ""
}
