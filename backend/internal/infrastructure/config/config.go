package config

import (
	"fmt"
	"os"
	"strings"
)

// Config holds all runtime configuration.
type Config struct {
	DatabaseURL      string
	OAAPIKey         string
	EmbedderAddr     string
	ACLAddr          string
	OIDCIssuer       string
	OIDCDiscoveryURL string
	OIDCClientID     string
	CORSOrigins      []string
	Port             string
	AuthDisabled     bool
}

// Load reads configuration exclusively from environment variables.
func Load() Config {
	cfg := Config{
		Port:             envOr("PORT", "8000"),
		DatabaseURL:      buildDatabaseURL(),
		EmbedderAddr:     envOr("EMBEDDER_ADDR", "embedder:50051"),
		ACLAddr:          envOr("ACL_ADDR", "acl-crawler:50052"),
		OAAPIKey:         os.Getenv("OA_API_KEY"),
		OIDCIssuer:       os.Getenv("OIDC_ISSUER"),
		OIDCDiscoveryURL: os.Getenv("OIDC_DISCOVERY_URL"),
		OIDCClientID:     os.Getenv("OIDC_CLIENT_ID"),
		AuthDisabled:     os.Getenv("AUTH_DISABLED") == "true",
	}

	if v := os.Getenv("CORS_ORIGINS"); v != "" {
		cfg.CORSOrigins = strings.Fields(v)
	}

	// Default discovery URL to issuer if not explicitly set.
	if cfg.OIDCDiscoveryURL == "" {
		cfg.OIDCDiscoveryURL = cfg.OIDCIssuer
	}

	return cfg
}

// buildDatabaseURL assembles the postgres connection string from individual
// DB_* environment variables.
func buildDatabaseURL() string {
	host := envOr("DB_HOST", "localhost")
	port := envOr("DB_PORT", "5432")
	user := envOr("DB_USER", "paper")
	password := os.Getenv("DB_PASSWORD")
	dbname := envOr("DB_NAME", "papers")
	return fmt.Sprintf("postgres://%s:%s@%s:%s/%s?sslmode=disable", user, password, host, port, dbname)
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
