package userctx

import "context"

type contextKey string

const (
	contextUserIDKey contextKey = "current_user_id"
	// SystemUserID is used by background jobs (pipeline, scheduler) that run
	// outside of any authenticated HTTP request.
	SystemUserID = "system"
)

// WithUserID stores the current user identifier in context.
func WithUserID(ctx context.Context, userID string) context.Context {
	return context.WithValue(ctx, contextUserIDKey, userID)
}

// UserIDFromContext returns the authenticated user identifier, or SystemUserID
// when called from a background job context.
func UserIDFromContext(ctx context.Context) string {
	if ctx != nil {
		if userID, ok := ctx.Value(contextUserIDKey).(string); ok && userID != "" {
			return userID
		}
	}
	return SystemUserID
}
