package auth

import "golang.org/x/crypto/bcrypt"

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
	// bcrypt otomatis pakai salt acak, jadi password yang sama hasilnya beda
	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	if err != nil {
		return "", err
	}
	return string(hash), nil
}

func CheckPassword(password, hash string) bool {
	// hash yang rusak / password salah -> error, jadi hasilnya false (tidak panic)
	err := bcrypt.CompareHashAndPassword([]byte(hash), []byte(password))
	return err == nil
}
