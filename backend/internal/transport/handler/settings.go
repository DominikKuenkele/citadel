package handler

import (
	"context"
	"encoding/json"
	"fmt"

	"connectrpc.com/connect"
	pcv1 "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1"
	pcconnect "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1/papercrawlerv1connect"
	featuresettings "github.com/dominikkuenkele/citadel/backend/internal/features/settings"
	"github.com/dominikkuenkele/citadel/backend/internal/features/settings/commands"
	settingsqueries "github.com/dominikkuenkele/citadel/backend/internal/features/settings/queries"
	"google.golang.org/protobuf/types/known/structpb"
)

// SettingsHandler implements SettingsServiceHandler.
type SettingsHandler struct {
	pcconnect.UnimplementedSettingsServiceHandler
	Repository featuresettings.QueryRepository
	Commander  featuresettings.CommandRepository
	Scorer     featuresettings.ScoreTrigger
}

// GetStats returns aggregate paper statistics.
func (h *SettingsHandler) GetStats(
	ctx context.Context,
	req *connect.Request[pcv1.GetStatsRequest],
) (*connect.Response[pcv1.GetStatsResponse], error) {
	query := &settingsqueries.GetStatsQuery{Repository: h.Repository}
	stats, err := query.Execute(ctx)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}

	resp := &pcv1.GetStatsResponse{
		TotalPapers:  int64(stats.TotalPapers),
		PeerReviewed: int64(stats.PeerReviewed),
		Preprints:    int64(stats.Preprints),
		Bookmarked:   int64(stats.Bookmarked),
		Starred:      int64(stats.Starred),
		Hidden:       int64(stats.Hidden),
		Enriched:     int64(stats.Enriched),
		Unenriched:   int64(stats.Unenriched),
		Embedded:     int64(stats.Embedded),
		Unembedded:   int64(stats.Unembedded),
	}

	resp.PipelineStateCounts = make(map[string]int64, len(stats.PipelineStateCounts))
	for state, count := range stats.PipelineStateCounts {
		resp.PipelineStateCounts[state] = int64(count)
	}

	return connect.NewResponse(resp), nil
}

// GetWeights returns the current ranking weights.
func (h *SettingsHandler) GetWeights(
	ctx context.Context,
	req *connect.Request[pcv1.GetWeightsRequest],
) (*connect.Response[pcv1.WeightsResponse], error) {
	query := &settingsqueries.GetWeightsQuery{Repository: h.Repository}
	w := query.Execute(ctx)
	return connect.NewResponse(&pcv1.WeightsResponse{
		Recency:   w.Recency,
		Citations: w.Citations,
		Keyword:   w.Keyword,
		Venue:     w.Venue,
		Velocity:  w.Velocity,
		Author:    w.Author,
	}), nil
}

// UpdateWeights persists new ranking weights.
func (h *SettingsHandler) UpdateWeights(
	ctx context.Context,
	req *connect.Request[pcv1.UpdateWeightsRequest],
) (*connect.Response[pcv1.WeightsResponse], error) {
	cmd := &commands.UpdateWeightsCommand{
		Recency:    req.Msg.Recency,
		Citations:  req.Msg.Citations,
		Keyword:    req.Msg.Keyword,
		Venue:      req.Msg.Venue,
		Velocity:   req.Msg.Velocity,
		Author:     req.Msg.Author,
		Repository: h.Commander,
		Scorer:     h.Scorer,
	}
	w, err := cmd.Execute(ctx)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	return connect.NewResponse(&pcv1.WeightsResponse{
		Recency:   w.Recency,
		Citations: w.Citations,
		Keyword:   w.Keyword,
		Venue:     w.Venue,
		Velocity:  w.Velocity,
		Author:    w.Author,
	}), nil
}

// ListSettings returns all settings as protobuf Values.
func (h *SettingsHandler) ListSettings(
	ctx context.Context,
	req *connect.Request[pcv1.ListSettingsRequest],
) (*connect.Response[pcv1.ListSettingsResponse], error) {
	query := &settingsqueries.ListSettingsQuery{Repository: h.Repository}
	raw, err := query.Execute(ctx)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}

	m := make(map[string]*structpb.Value, len(raw))
	for key, val := range raw {
		rawMsg, ok := val.(json.RawMessage)
		if !ok {
			continue
		}
		v, err := jsonRawToProtoValue(rawMsg)
		if err != nil {
			continue
		}
		m[key] = v
	}
	return connect.NewResponse(&pcv1.ListSettingsResponse{Settings: m}), nil
}

// UpdateSetting persists a single setting.
func (h *SettingsHandler) UpdateSetting(
	ctx context.Context,
	req *connect.Request[pcv1.UpdateSettingRequest],
) (*connect.Response[pcv1.GetSettingResponse], error) {
	if req.Msg.Value == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("value required"))
	}
	val := protoValueToAny(req.Msg.Value)
	if err := h.Commander.SetSetting(ctx, req.Msg.Key, val); err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	h.Commander.InvalidateSettingsCache()
	if h.Scorer != nil && shouldTriggerScoresForKey(req.Msg.Key) {
		h.Scorer.TriggerScores()
	}

	query := &settingsqueries.GetSettingQuery{
		Key:        req.Msg.Key,
		Repository: h.Repository,
	}
	row, _ := query.Execute(ctx)
	resp := &pcv1.GetSettingResponse{Key: req.Msg.Key}
	if row != nil {
		rawMsg, ok := row.Value.(json.RawMessage)
		if ok {
			v, _ := jsonRawToProtoValue(rawMsg)
			resp.Value = v
		}
	}
	return connect.NewResponse(resp), nil
}

func shouldTriggerScoresForKey(key string) bool {
	switch key {
	case "ranking_weights":
		return true
	default:
		return false
	}
}

// ── Conversion helpers ────────────────────────────────────────────────────────

func jsonRawToProtoValue(raw json.RawMessage) (*structpb.Value, error) {
	var v interface{}
	if err := json.Unmarshal(raw, &v); err != nil {
		return nil, err
	}
	return structpb.NewValue(v)
}

func protoValueToAny(v *structpb.Value) interface{} {
	if v == nil {
		return nil
	}
	raw, _ := v.MarshalJSON()
	var out interface{}
	_ = json.Unmarshal(raw, &out)
	return out
}
