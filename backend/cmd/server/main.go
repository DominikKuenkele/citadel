// Command server starts the citadel Go backend.
//
// Startup sequence:
//  1. Load config from environment
//  2. Open PostgreSQL connection pool
//  3. Seed default settings
//  4. Build Connect clients (with gRPC over h2c) for Embedder and ACL Crawler
//  5. Register Connect RPC handlers
//  6. Start the cron scheduler
//  7. Listen with h2c (HTTP/2 cleartext) for Connect + gRPC
package main

import (
	"context"
	"crypto/tls"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"connectrpc.com/connect"
	"github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1/papercrawlerv1connect"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/auth"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/config"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/crawler/openalex"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/db"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/pipeline"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/scheduler"
	"github.com/dominikkuenkele/citadel/backend/internal/transport/handler"
	"github.com/rs/cors"
	"golang.org/x/net/http2"
	"golang.org/x/net/http2/h2c"
)

func main() {
	cfg := config.Load()

	slog.SetDefault(slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{
		Level: slog.LevelInfo,
	})))

	// ── Database ──────────────────────────────────────────────────────────────
	ctx := context.Background()
	store, err := db.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		slog.Error("failed to connect to database", "err", err)
		os.Exit(1)
	}
	defer store.Close()

	// Seed default settings (no-op if already present).
	if err := store.SeedDefaults(ctx, defaultSettings()); err != nil {
		slog.Warn("seed defaults failed", "err", err)
	}

	// ── Connect clients for Python microservices (gRPC over plain HTTP/2) ────
	//
	// The Python services speak standard gRPC (HTTP/2 + application/grpc).
	// We use an h2c (cleartext HTTP/2) transport with connect.WithGRPC() so
	// the Connect library emits proper gRPC frames.
	h2cTransport := &http2.Transport{
		AllowHTTP: true,
		DialTLSContext: func(ctx context.Context, network, addr string, _ *tls.Config) (net.Conn, error) {
			return (&net.Dialer{}).DialContext(ctx, network, addr)
		},
	}
	h2cHTTPClient := &http.Client{Transport: h2cTransport}

	embedderClient := papercrawlerv1connect.NewEmbedderServiceClient(
		h2cHTTPClient,
		"http://"+cfg.EmbedderAddr,
		connect.WithGRPC(),
	)
	aclClient := papercrawlerv1connect.NewACLServiceClient(
		h2cHTTPClient,
		"http://"+cfg.ACLAddr,
		connect.WithGRPC(),
	)

	// ── Pipeline workers ─────────────────────────────────────────────────────
	oaClient := openalex.New(cfg.OAAPIKey, store)
	pipelineWorkers := &pipeline.Workers{
		Papers:   store,
		Settings: store,
		ACLState: store,
		OA:       oaClient,
		Embedder: embedderClient,
		ACL:      aclClient,
	}

	// ── Scheduler ─────────────────────────────────────────────────────────────
	sched := scheduler.New(pipelineWorkers)
	sched.Start()
	defer sched.Stop()

	// ── Connect RPC mux ───────────────────────────────────────────────────────
	mux := http.NewServeMux()

	paperHandler := &handler.PaperHandler{Papers: store, Commands: store, Settings: store, Embedder: pipelineWorkers}
	crawlHandler := &handler.CrawlHandler{Scheduler: sched, Repository: store, Reader: store, Papers: store, ACLState: store, ACL: pipelineWorkers.ACL}
	settingsHandler := &handler.SettingsHandler{Repository: store, Commander: store, Scorer: sched}
	clustersHandler := &handler.ClustersHandler{Repository: store, Commander: store}

	mux.Handle(papercrawlerv1connect.NewPaperServiceHandler(paperHandler))
	mux.Handle(papercrawlerv1connect.NewCrawlServiceHandler(crawlHandler))
	mux.Handle(papercrawlerv1connect.NewSettingsServiceHandler(settingsHandler))
	mux.Handle(papercrawlerv1connect.NewClustersServiceHandler(clustersHandler))

	// ── CORS ──────────────────────────────────────────────────────────────────
	corsMiddleware := cors.New(cors.Options{
		AllowedOrigins: cfg.CORSOrigins,
		AllowedMethods: []string{"GET", "POST", "OPTIONS"},
		AllowedHeaders: []string{
			"Content-Type", "Connect-Protocol-Version",
			"Connect-Timeout-Ms", "Grpc-Timeout", "X-Grpc-Web",
			"X-User-Agent", "Authorization",
		},
		ExposedHeaders:   []string{"Grpc-Status", "Grpc-Message"},
		AllowCredentials: false,
		MaxAge:           7200,
	})
	var oidcMW *auth.Middleware
	if cfg.AuthDisabled {
		oidcMW = auth.NewDisabled()
	} else {
		var authErr error
		oidcMW, authErr = auth.New(ctx, cfg.OIDCIssuer, cfg.OIDCDiscoveryURL, cfg.OIDCClientID)
		if authErr != nil {
			slog.Error("failed to initialise OIDC middleware", "err", authErr)
			os.Exit(1)
		}
	}
	// valid OIDC token.
	topMux := http.NewServeMux()
	topMux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	topMux.Handle("/", oidcMW.Handler(mux))

	// CORS wraps everything so preflight OPTIONS requests are answered before
	// hitting the OIDC auth check.
	topMuxWithCORS := corsMiddleware.Handler(topMux)

	// ── HTTP server (h2c — HTTP/2 cleartext for Connect protocol) ─────────────
	addr := ":" + cfg.Port
	srv := &http.Server{
		Addr:         addr,
		Handler:      h2c.NewHandler(logRequests(topMuxWithCORS), &http2.Server{}),
		ReadTimeout:  60 * time.Second,
		WriteTimeout: 60 * time.Second,
	}

	slog.Info("citadel backend starting", "addr", addr)

	// Graceful shutdown on SIGINT / SIGTERM.
	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)

	go func() {
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			slog.Error("server error", "err", err)
			os.Exit(1)
		}
	}()

	<-quit
	slog.Info("shutting down...")
	shutCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutCtx); err != nil {
		slog.Error("shutdown error", "err", err)
	}
}

// logRequests is an HTTP middleware that logs every request at Info level.
func logRequests(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		slog.Info("request", "method", r.Method, "path", r.URL.Path)
		next.ServeHTTP(w, r)
	})
}

// defaultSettings returns the seed values written to the DB on first startup.
func defaultSettings() map[string]any {
	return map[string]any{
		"arxiv_categories": []string{"cs.CL", "cs.AI", "cs.LG", "cs.IR"},
		"venue_tier1_keywords": []string{
			"ACL", "EMNLP", "NAACL", "ICLR", "NeurIPS", "ICML", "AAAI", "IJCAI",
			"Nature", "Science", "Cell",
		},
		"venue_tier2_keywords": []string{
			"COLING", "EACL", "AACL", "CoNLL", "SemEval", "Findings",
			"SIGDIAL", "TACL", "Computational Linguistics",
			"CVPR", "ICCV", "ECCV", "ACM",
		},
		"venue_scores": map[string]any{
			"acl": 1.0, "emnlp": 1.0, "naacl": 1.0, "iclr": 1.0,
			"neurips": 1.0, "icml": 1.0, "aaai": 0.9, "ijcai": 0.9,
			"tacl": 1.0, "cl": 0.9, "eacl": 0.8, "coling": 0.8,
			"aacl": 0.75, "conll": 0.75, "semeval": 0.7, "findings": 0.8,
		},
		"acl_venue_scores": map[string]any{
			"acl": 1.0, "emnlp": 1.0, "naacl": 1.0, "tacl": 1.0,
			"cl": 0.9, "eacl": 0.8, "coling": 0.8, "aacl": 0.75,
			"conll": 0.75, "findings": 0.8,
		},
		"ranking_weights": map[string]any{
			"recency": 0.15, "citations": 0.10, "keyword": 0.25,
			"venue": 0.25, "velocity": 0.15, "author": 0.10,
		},
		"pipeline_chunk_size":            1000,
		"crawl_interval_seconds":         86400,
		"enrich_interval_seconds":        30,
		"embed_interval_seconds":         30,
		"embed_batch_size":               200,
		"enrich_batch_size":              1000,
		"enrich_retry_failed_enabled":    true,
		"enrich_retry_failed_batch_size": 250,
		"enrich_max_retries":             7,
		"enrich_retry_after_hours":       24,
		"enrich_error_cooldown_seconds":  10,
		"refresh_batch_size":             200,
		"author_refresh_days":            30,
		"citation_refresh_days_new":      7,
		"citation_refresh_days_mid":      30,
		"citation_refresh_days_old":      90,
	}
}
