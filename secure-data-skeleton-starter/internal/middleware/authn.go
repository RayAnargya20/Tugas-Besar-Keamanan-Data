// TASK A4, A5, A6 — authentication, authorization and accounting middleware. YOURS.
package middleware

import (
	"net/http"
	"strings"

	"onprem_release/internal/auth"
	"onprem_release/internal/httpx"
	"onprem_release/internal/model"
	"onprem_release/internal/store"
)

// TASK A4 — AuthN.
//
// Read "Authorization: Bearer <token>", validate it with auth.ValidateToken, make sure
// the user STILL EXISTS (s.GetUserByID), put a model.UserContext into the request
// context (model.ContextWithUser), then call next. On any problem answer 401 with a
// generic message. The role must come from the database, not from the token.
//
// Accounting hook: after the user is VERIFIED, fill the audit info of the request so the
// Audit middleware can log who it was:
//   if info := model.AuditInfoFromContext(ctx); info != nil { id := user.ID; info.UserID = &id; info.Username = user.Username }
// Never copy a username from an unverified token into the log.
func AuthN(s *store.Store) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			header := r.Header.Get("Authorization")
			if !strings.HasPrefix(header, "Bearer ") {
				httpx.Error(w, http.StatusUnauthorized, "unauthorized")
				return
			}
			token := strings.TrimSpace(strings.TrimPrefix(header, "Bearer "))
			if token == "" || strings.Count(token, ".") != 2 || strings.ContainsAny(token, " \t\r\n") {
				httpx.Error(w, http.StatusUnauthorized, "unauthorized")
				return
			}

			claims, err := auth.ValidateToken(token)
			if err != nil || claims == nil || s == nil {
				httpx.Error(w, http.StatusUnauthorized, "unauthorized")
				return
			}

			ctx := r.Context()
			user, err := s.GetUserByID(ctx, claims.UserID)
			if err != nil || user == nil {
				httpx.Error(w, http.StatusUnauthorized, "unauthorized")
				return
			}

			// Role is always loaded from the database rather than trusted from JWT claims.
			ctx = model.ContextWithUser(ctx, model.UserContext{
				ID:       user.ID,
				Username: user.Username,
				Role:     user.Role,
			})

			if info := model.AuditInfoFromContext(ctx); info != nil {
				id := user.ID
				info.UserID = &id
				info.Username = user.Username
			}

			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}
