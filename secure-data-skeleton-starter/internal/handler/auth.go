package handler

import (
	"errors"
	"net/http"
	"sync"
	"time"

	"onprem_release/internal/auth"
	"onprem_release/internal/httpx"
	"onprem_release/internal/model"
	"onprem_release/internal/store"
)

// TASK A1 — login.
//
// POST /api/v1/login   {"username": "...", "password": "..."}
//
//  1. Read the body (httpx.DecodeJSON); a missing field -> 400.
//  2. Tell the audit middleware which username was attempted:
//       if info := model.AuditInfoFromContext(r.Context()); info != nil { info.Username = ... }
//  3. LOCKOUT: after 5 failed attempts in a row for a username, answer 429 for the next
//     15 minutes for that username, even with the correct password. A successful
//     login resets the counter. Check the lockout BEFORE checking the password.
//     A package-level variable is enough, for example:
//       var (mu sync.Mutex; fails = map[string]int{}; lockedUntil = map[string]time.Time{})
//     (the mutex is needed because every request runs in its own goroutine).
//     Count failures for unknown usernames too, otherwise 429 tells which names exist.
//  4. Find the user (h.Store.GetUserByUsername; store.ErrNotFound means unknown user).
//     An unknown user and a wrong password must give the SAME answer: 401
//     {"error": "invalid credentials"}, and should take about the same time
//     (hint: still run auth.CheckPassword against a dummy hash when the user does not exist).
//  5. On success: auth.GenerateToken(user, h.Cfg.JWTTTL), set info.UserID, answer 200 {"token": "..."}.
// Server errors: httpx.ServerError. Never put a password or a token in a log.
// Check: make run, then make check-api (the login, lockout and audit lines).
const (
	maxFails    = 5
	lockoutTime = 15 * time.Minute
)

// penghitung gagal login per username (mutex karena tiap request jalan di goroutine sendiri)
var (
	mu          sync.Mutex
	fails       = map[string]int{}
	lockedUntil = map[string]time.Time{}
)

// hash palsu untuk username yang tidak ada, supaya waktu responsnya mirip dengan password salah
var dummyHash, _ = auth.HashPassword("dummy-password-for-timing")

type loginRequest struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

func (h *Handler) Login(w http.ResponseWriter, r *http.Request) {
	// 1. baca body
	var req loginRequest
	if err := httpx.DecodeJSON(w, r, &req); err != nil || req.Username == "" || req.Password == "" {
		httpx.Error(w, http.StatusBadRequest, "username and password are required")
		return
	}

	// 2. kasih tahu middleware audit username yang dicoba
	info := model.AuditInfoFromContext(r.Context())
	if info != nil {
		info.Username = req.Username
	}

	// 3. cek lockout SEBELUM cek password. Percobaan langsung dihitung di sini
	//    (sebelum bcrypt) supaya banyak request paralel tidak bisa lolos dari batas 5.
	mu.Lock()
	if until, ok := lockedUntil[req.Username]; ok {
		if time.Now().Before(until) {
			mu.Unlock()
			httpx.Error(w, http.StatusTooManyRequests, "too many failed attempts, try again later")
			return
		}
		delete(lockedUntil, req.Username) // masa lockout sudah habis
	}
	fails[req.Username]++
	if fails[req.Username] >= maxFails {
		lockedUntil[req.Username] = time.Now().Add(lockoutTime)
		delete(fails, req.Username)
	}
	mu.Unlock()

	// 4. cari user; user tidak dikenal dan password salah dapat jawaban yang SAMA
	user, err := h.Store.GetUserByUsername(r.Context(), req.Username)
	if err != nil && !errors.Is(err, store.ErrNotFound) {
		httpx.ServerError(w, err)
		return
	}
	if user == nil {
		auth.CheckPassword(req.Password, dummyHash) // biar waktunya sama
		httpx.Error(w, http.StatusUnauthorized, "invalid credentials")
		return
	}
	if !auth.CheckPassword(req.Password, user.PasswordHash) {
		httpx.Error(w, http.StatusUnauthorized, "invalid credentials")
		return
	}

	// 5. berhasil: reset penghitung, buat token
	mu.Lock()
	delete(fails, req.Username)
	delete(lockedUntil, req.Username)
	mu.Unlock()

	token, err := auth.GenerateToken(user, h.Cfg.JWTTTL)
	if err != nil {
		httpx.ServerError(w, err)
		return
	}
	if info != nil {
		id := user.ID
		info.UserID = &id
	}
	httpx.JSON(w, http.StatusOK, map[string]string{"token": token})
}
