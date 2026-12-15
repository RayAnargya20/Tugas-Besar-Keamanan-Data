package auth

import "onprem_release/internal/todo"

// TASK A2 — password hashing.
//
// HashPassword turns a plaintext password into a string you can store in
// users.password_hash. CheckPassword verifies a login attempt against it.
//
// Use bcrypt (golang.org/x/crypto/bcrypt) or Argon2id. Never store a password in
// plaintext and never use a plain fast hash (MD5, SHA-256).
// CheckPassword returns false (not a panic) for a wrong password or a malformed hash.
// Test it with: go test ./internal/auth -run Password -v

func HashPassword(password string) (string, error) {
	return "", todo.ErrNotImplemented
}

func CheckPassword(password, hash string) bool {
	return false
}
