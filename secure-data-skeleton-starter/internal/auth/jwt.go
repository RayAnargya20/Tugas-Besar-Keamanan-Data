// Claims and LoadKeys are PROVIDED. GenerateToken and ValidateToken are YOURS (task A3).
package auth

import (
	"crypto/rsa"
	"os"
	"time"

	"onprem_release/internal/model"
	"onprem_release/internal/todo"

	"github.com/golang-jwt/jwt/v5"
)

type Claims struct {
	UserID   int    `json:"user_id"`
	Username string `json:"username"`
	Role     string `json:"role"`
	jwt.RegisteredClaims
}

var (
	privateKey *rsa.PrivateKey
	publicKey  *rsa.PublicKey
)

func LoadKeys(privPath, pubPath string) error {
	privPEM, err := os.ReadFile(privPath)
	if err != nil {
		return err
	}
	privateKey, err = jwt.ParseRSAPrivateKeyFromPEM(privPEM)
	if err != nil {
		return err
	}
	pubPEM, err := os.ReadFile(pubPath)
	if err != nil {
		return err
	}
	publicKey, err = jwt.ParseRSAPublicKeyFromPEM(pubPEM)
	return err
}

// TASK A3 — issue and verify tokens. RS256 ONLY.
//
// GenerateToken signs a token for the user with the PRIVATE key (privateKey, loaded
// by LoadKeys). It must set user_id, username, role, iat and exp (now + ttl).
//
// ValidateToken checks a token string with the PUBLIC key (publicKey) and returns its
// claims. It must reject: a bad signature, an expired token, a malformed token,
// and any token whose signing method is not RS256 (look at jwt.WithValidMethods).
// Think about why the "alg" header must never decide how you verify.
// Test it with: go test ./internal/auth -run Token -v

func GenerateToken(user *model.User, ttl time.Duration) (string, error) {
	return "", todo.ErrNotImplemented
}

func ValidateToken(tokenString string) (*Claims, error) {
	return nil, todo.ErrNotImplemented
}
