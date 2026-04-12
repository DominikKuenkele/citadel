// Package model defines the shared data structures used across the Go backend.
// These are plain Go structs — no ORM tags, no DB coupling.
package model

import "time"

// Paper mirrors the papers table.
type Paper struct {
	ID                       string
	ArxivID                  *string
	DOI                      *string
	Title                    string
	Abstract                 *string
	Authors                  *string
	PublishedDate            *time.Time
	DatePrecision            string
	Venue                    *string
	VenueNormalized          *string
	VenueTier                float64
	CitationCount            int
	InfluentialCitationCount int
	MaxAuthorHindex          int
	Categories               *string
	URL                      *string
	ScoreKeyword             float64
	ScoreCitations           float64
	ScoreVenue               float64
	ScoreAuthor              float64
	ScoreStatic              float64
	IsPeerReviewed           bool
	Bookmarked               bool
	Starred                  bool
	Hidden                   bool
	ReadAt                   *time.Time
	AbstractEmbedding        []float32
	EnrichedAt               *time.Time
	EnrichTriedAt            *time.Time
	EnrichError              *string
	EnrichRetryCount         int
	EmbedTriedAt             *time.Time
	EmbedError               *string
}

// Author mirrors the authors table (used as h-index cache).
type Author struct {
	S2AuthorID string
	Name       *string
	Hindex     int
	FetchedAt  *time.Time
}

// PaperData is the lightweight struct produced by crawl sources (arXiv, ACL)
// before a paper is written to the DB.
type PaperData struct {
	ID                       string
	ArxivID                  *string
	DOI                      *string
	Title                    string
	Abstract                 *string
	Authors                  *string
	PublishedDate            *time.Time
	DatePrecision            string
	Venue                    *string
	VenueNormalized          *string
	VenueTier                float64
	CitationCount            int
	InfluentialCitationCount int
	IsPeerReviewed           bool
	Categories               string
	URL                      string
}

// EnrichmentResult carries the data returned by OpenAlex for a single paper.
type EnrichmentResult struct {
	CitationCount            int
	InfluentialCitationCount int
	Venue                    *string
	VenueNormalized          *string
	VenueTier                float64
	IsPeerReviewed           bool
	MaxAuthorHindex          int
}

type StableScoreUpdate struct {
	PaperID        string
	ScoreCitations float64
	ScoreVenue     float64
	ScoreAuthor    float64
	ScoreStatic    float64
}

// Cluster is a named collection of keywords used for semantic ranking.
type Cluster struct {
	ID       string   `json:"id"`
	Name     string   `json:"name"`
	Keywords []string `json:"keywords"`
}

// Weights holds the six ranking dimension weights loaded from settings.
type Weights struct {
	Recency   float64
	Citations float64
	Keyword   float64
	Venue     float64
	Velocity  float64
	Author    float64
}

// DefaultWeights returns the standard ranking weights.
func DefaultWeights() Weights {
	return Weights{
		Recency:   0.15,
		Citations: 0.10,
		Keyword:   0.25,
		Venue:     0.25,
		Velocity:  0.15,
		Author:    0.10,
	}
}
