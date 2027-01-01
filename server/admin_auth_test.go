package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const (
	testAdminUser   = "ptmate-admin"
	testAdminPass   = "correct-horse-battery"
	testAdminSecret = "0123456789abcdef0123456789abcdef0123456789abcdef"
)

func setValidAdminEnv(t *testing.T) {
	t.Helper()
	t.Setenv("ADMIN_USERNAME", testAdminUser)
	t.Setenv("ADMIN_PASSWORD", testAdminPass)
	t.Setenv("ADMIN_JWT_SECRET", testAdminSecret)
}

func TestValidateAdminConfigRejectsInsecureValues(t *testing.T) {
	cases := []struct {
		name   string
		user   string
		pass   string
		secret string
	}{
		{"missing username", "", testAdminPass, testAdminSecret},
		{"missing password", testAdminUser, "", testAdminSecret},
		{"missing secret", testAdminUser, testAdminPass, ""},
		{"example defaults", defaultAdminUsername, defaultAdminPassword, testAdminSecret},
		{"example secret", testAdminUser, testAdminPass, defaultAdminJWTSecret},
		{"example password with custom user", testAdminUser, defaultAdminPassword, testAdminSecret},
		{"placeholder username", "replace_with_admin_username", testAdminPass, testAdminSecret},
		{"placeholder password", testAdminUser, "replace_with_strong_password", testAdminSecret},
		{"placeholder secret", testAdminUser, testAdminPass, "replace_with_random_jwt_secret_at_least_32_chars"},
		{"whitespace password", testAdminUser, "        ", testAdminSecret},
		{"whitespace secret", testAdminUser, testAdminPass, "                                "},
		{"short password", testAdminUser, "short", testAdminSecret},
		{"short secret", testAdminUser, testAdminPass, "too-short"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("ADMIN_USERNAME", tc.user)
			t.Setenv("ADMIN_PASSWORD", tc.pass)
			t.Setenv("ADMIN_JWT_SECRET", tc.secret)
			require.Error(t, ValidateAdminConfig())
		})
	}
}

func TestValidateAdminConfigAcceptsStrongValues(t *testing.T) {
	setValidAdminEnv(t)
	require.NoError(t, ValidateAdminConfig())
}

func TestCredentialsMatch(t *testing.T) {
	assert.True(t, credentialsMatch(testAdminUser, testAdminUser, testAdminPass, testAdminPass))
	assert.False(t, credentialsMatch(testAdminUser, testAdminUser, "wrong", testAdminPass))
	assert.False(t, credentialsMatch("other", testAdminUser, testAdminPass, testAdminPass))
}

func TestAdminLoginHandlerRejectsWhenCredentialsUnconfigured(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("ADMIN_USERNAME", "")
	t.Setenv("ADMIN_PASSWORD", "")
	t.Setenv("ADMIN_JWT_SECRET", testAdminSecret)
	adminLoginLimiter = newLoginRateLimiter()
	t.Cleanup(func() { adminLoginLimiter = newLoginRateLimiter() })

	c, w := newAdminLoginContext(t, map[string]string{"username": "", "password": ""}, "203.0.113.12:5000")
	AdminLoginHandler(c)

	require.Equal(t, http.StatusUnauthorized, w.Code)
}

func TestLoginRateLimiterLocksAfterFailures(t *testing.T) {
	now := time.Now()
	limiter := newLoginRateLimiter()
	limiter.now = func() time.Time { return now }

	for i := 0; i < loginMaxFailuresPerIP-1; i++ {
		allowed, _ := limiter.allow("203.0.113.5")
		require.True(t, allowed)
		limiter.recordFailure("203.0.113.5")
	}

	allowed, _ := limiter.allow("203.0.113.5")
	require.True(t, allowed)
	limiter.recordFailure("203.0.113.5") // 第 5 次失败触发锁定

	allowed, retryAfter := limiter.allow("203.0.113.5")
	require.False(t, allowed)
	require.Greater(t, retryAfter, time.Duration(0))

	// 其它来源不受影响。
	allowed, _ = limiter.allow("203.0.113.6")
	require.True(t, allowed)

	// 锁定窗口过期后恢复。
	now = now.Add(loginLockout + time.Minute)
	allowed, _ = limiter.allow("203.0.113.5")
	require.True(t, allowed)

	// 成功登录会清空该来源的失败记录。
	limiter.recordFailure("203.0.113.7")
	limiter.reset("203.0.113.7")
	allowed, _ = limiter.allow("203.0.113.7")
	require.True(t, allowed)
}

func newAdminLoginContext(t *testing.T, body map[string]string, remoteAddr string) (*gin.Context, *httptest.ResponseRecorder) {
	t.Helper()

	payload, err := json.Marshal(body)
	require.NoError(t, err)
	req, err := http.NewRequest(http.MethodPost, "/api/v1/admin/login", bytes.NewBuffer(payload))
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	req.RemoteAddr = remoteAddr

	w := httptest.NewRecorder()
	c, _ := gin.CreateTestContext(w)
	c.Request = req
	return c, w
}

func TestAdminLoginHandlerRejectsBadCredentialsAndLocksOut(t *testing.T) {
	gin.SetMode(gin.TestMode)
	setValidAdminEnv(t)
	adminLoginLimiter = newLoginRateLimiter()
	t.Cleanup(func() { adminLoginLimiter = newLoginRateLimiter() })

	c, w := newAdminLoginContext(t, map[string]string{"username": testAdminUser, "password": "wrong"}, "203.0.113.10:5000")
	AdminLoginHandler(c)
	require.Equal(t, http.StatusUnauthorized, w.Code)

	// 继续失败直到触发限流。
	var lastCode int
	for i := 0; i < loginMaxFailuresPerIP; i++ {
		c, w = newAdminLoginContext(t, map[string]string{"username": testAdminUser, "password": "wrong"}, "203.0.113.10:5000")
		AdminLoginHandler(c)
		lastCode = w.Code
	}
	require.Equal(t, http.StatusTooManyRequests, lastCode)
	require.NotEmpty(t, w.Header().Get("Retry-After"))

	// 被锁定后即使密码正确也不再放行。
	c, w = newAdminLoginContext(t, map[string]string{"username": testAdminUser, "password": testAdminPass}, "203.0.113.10:5000")
	AdminLoginHandler(c)
	require.Equal(t, http.StatusTooManyRequests, w.Code)
}

func TestClientAddressForLimitIgnoresForwardedFor(t *testing.T) {
	c, _ := newAdminLoginContext(t, map[string]string{}, "203.0.113.20:5000")
	c.Request.Header.Set("X-Forwarded-For", "198.51.100.7")
	require.Equal(t, "203.0.113.20", clientAddressForLimit(c))
}

func TestAdminLoginRateLimitIgnoresForwardedFor(t *testing.T) {
	gin.SetMode(gin.TestMode)
	setValidAdminEnv(t)
	adminLoginLimiter = newLoginRateLimiter()
	t.Cleanup(func() { adminLoginLimiter = newLoginRateLimiter() })

	for i := 0; i < loginMaxFailuresPerIP; i++ {
		c, w := newAdminLoginContext(t, map[string]string{"username": testAdminUser, "password": "wrong"}, "203.0.113.21:5000")
		c.Request.Header.Set("X-Forwarded-For", fmt.Sprintf("198.51.100.%d", i+1))
		AdminLoginHandler(c)
		require.Equal(t, http.StatusUnauthorized, w.Code)
	}

	c, w := newAdminLoginContext(t, map[string]string{"username": testAdminUser, "password": testAdminPass}, "203.0.113.21:5000")
	c.Request.Header.Set("X-Forwarded-For", "198.51.100.99")
	AdminLoginHandler(c)
	require.Equal(t, http.StatusTooManyRequests, w.Code)
	require.NotEmpty(t, w.Header().Get("Retry-After"))
}

func TestLoginRateLimiterCapsTrackedIPs(t *testing.T) {
	limiter := newLoginRateLimiter()
	for i := 0; i < loginMaxTrackedIPs+100; i++ {
		limiter.recordFailure(fmt.Sprintf("198.51.100.%d", i))
	}
	require.LessOrEqual(t, len(limiter.entries), loginMaxTrackedIPs)
}

func TestAdminLoginHandlerIssuesTokenForValidCredentials(t *testing.T) {
	gin.SetMode(gin.TestMode)
	setValidAdminEnv(t)
	adminLoginLimiter = newLoginRateLimiter()
	t.Cleanup(func() { adminLoginLimiter = newLoginRateLimiter() })

	c, w := newAdminLoginContext(t, map[string]string{"username": testAdminUser, "password": testAdminPass}, "203.0.113.11:5000")
	AdminLoginHandler(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
	assert.Contains(t, w.Body.String(), "token")
}
