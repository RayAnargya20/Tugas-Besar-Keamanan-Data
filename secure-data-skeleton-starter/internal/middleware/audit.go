package middleware

import (
	"context"
	"log"
	"net/http"
	"net/url"
	"strings"

	"onprem_release/internal/httpx"
	"onprem_release/internal/model"
	"onprem_release/internal/store"
)

const maxAuditUsernameLen = 50

var sensitiveQueryKeys = map[string]struct{}{
	"password":      {},
	"passwd":        {},
	"token":         {},
	"access_token":  {},
	"secret":        {},
	"authorization": {},
}

func truncateRunes(s string, max int) string {
	r := []rune(s)
	if len(r) <= max {
		return s
	}
	return string(r[:max])
}

func sanitizeQuery(raw string) string {
	if raw == "" {
		return ""
	}
	vals, err := url.ParseQuery(raw)
	if err != nil {
		return raw
	}
	redacted := false
	for k := range vals {
		if _, isSensitive := sensitiveQueryKeys[strings.ToLower(k)]; isSensitive {
			vals.Set(k, "[REDACTED]")
			redacted = true
		}
	}
	if !redacted {
		return raw
	}
	return vals.Encode()
}

// TASK A6 — accounting.
//
// Audit is the OUTERMOST middleware of a route, so it also records denied requests
// (401, 403) and login attempts (including 429).
//  1. create `info := &model.AuditInfo{}` and put it into the request context
//     (model.ContextWithAuditInfo) BEFORE calling next; AuthN and Login fill it in
//  2. wrap the ResponseWriter with httpx.NewStatusRecorder to learn the status code
//  3. after next has run, write one row with s.InsertAuditLog: user id and username
//     from info (empty when unknown), method, path, query, status code,
//     httpx.ClientIP(r) and the user agent. If writing fails, log it and carry on.
// Use context.WithoutCancel(r.Context()) so a client that disconnects does not lose the entry.
// audit_logs.username is VARCHAR(50): cut a longer attempted username to 50 characters,
// otherwise the INSERT fails and an attacker's login attempt disappears from the log.
// Never store a password or a token.
func Audit(s *store.Store) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			info := &model.AuditInfo{}
			ctx := model.ContextWithAuditInfo(r.Context(), info)
			rec := httpx.NewStatusRecorder(w)

			next.ServeHTTP(rec, r.WithContext(ctx))

			entry := model.AuditLog{
				UserID:     info.UserID,
				Username:   truncateRunes(info.Username, maxAuditUsernameLen),
				Method:     r.Method,
				Path:       r.URL.Path,
				Query:      sanitizeQuery(r.URL.RawQuery),
				StatusCode: rec.Status,
				IPAddress:  httpx.ClientIP(r),
				UserAgent:  r.UserAgent(),
			}
			if err := s.InsertAuditLog(context.WithoutCancel(ctx), entry); err != nil {
				log.Printf("audit log write failed: %v", err)
			}
		})
	}
}
