// Package ranker computes scores for papers.
//
// Scoring model (mirrors Python backend):
//
// score_static   = w_keyword*K + w_citations*C + w_venue*V + w_author*A
// score_total    = score_static + w_recency*R + w_velocity*Vel
//
// All sub-scores are normalised to [0, 1].
package ranker

import (
	"math"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// CorpusStats holds normalisation constants refreshed once per pipeline run.
type CorpusStats struct {
	MaxCitations float64
	MaxHindex    float64
}

// Static returns the persisted metadata score components.
func Static(p *model.Paper, s *CorpusStats, w model.Weights) (scoreCitations, scoreVenue, scoreAuthor, scoreStatic float64) {
	scoreCitations = citationScore(p, s)
	scoreVenue = float64(p.VenueTier)
	scoreAuthor = authorScore(p, s)
	scoreStatic = w.Citations*scoreCitations + w.Venue*scoreVenue + w.Author*scoreAuthor
	return
}

// citationScore normalises citation count to [0, 1] using a log scale.
func citationScore(p *model.Paper, s *CorpusStats) float64 {
	if s.MaxCitations <= 0 {
		return 0
	}
	return clamp(math.Log1p(float64(p.CitationCount))/math.Log1p(s.MaxCitations), 0, 1)
}

// authorScore normalises max_author_hindex.
func authorScore(p *model.Paper, s *CorpusStats) float64 {
	if s.MaxHindex <= 0 {
		return 0
	}
	return clamp(float64(p.MaxAuthorHindex)/s.MaxHindex, 0, 1)
}

// BuildStats computes corpus-level normalisation constants from a paper list.
func BuildStats(papers []*model.Paper) *CorpusStats {
	var maxCit, maxHindex float64
	for _, p := range papers {
		if c := float64(p.CitationCount); c > maxCit {
			maxCit = c
		}
		if h := float64(p.MaxAuthorHindex); h > maxHindex {
			maxHindex = h
		}
	}
	return &CorpusStats{
		MaxCitations: maxCit,
		MaxHindex:    maxHindex,
	}
}

// ── Helpers ───────────────────────────────────────────────────────────────────

func clamp(v, lo, hi float64) float64 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}
