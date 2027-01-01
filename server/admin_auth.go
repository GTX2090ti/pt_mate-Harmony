package main

import (
	"crypto/sha256"
	"crypto/subtle"
	"errors"
	"fmt"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
	jwt "github.com/golang-jwt/jwt/v5"
)

// 示例 / 历史默认值。启动校验会拒绝这些值，避免照抄 .env.example 就上线。
const (
	defaultAdminUsername  = "admin"
	defaultAdminPassword  = "change_me"
	defaultAdminJWTSecret = "super_secret_key"

	minAdminPasswordLength = 8
	minAdminJWTSecretLen   = 32
)

type AdminClaims struct {
	Username string `json:"username"`
	jwt.RegisteredClaims
}

// adminCredentials 只读取环境变量，不再回退到默认账号密码。
// 缺配置时由 ValidateAdminConfig 在启动阶段拦截。
func adminCredentials() (string, string) {
	return os.Getenv("ADMIN_USERNAME"), os.Getenv("ADMIN_PASSWORD")
}

func adminSecret() string {
	return os.Getenv("ADMIN_JWT_SECRET")
}

// isPlaceholderConfigValue 识别示例配置里的占位值，避免直接照抄 .env.example 启动。
func isPlaceholderConfigValue(value string) bool {
	trimmed := strings.ToLower(strings.TrimSpace(value))
	return strings.HasPrefix(trimmed, "replace_with_") ||
		trimmed == "your_github_webhook_secret" ||
		trimmed == "your_password"
}

// ValidateAdminConfig 在启动阶段校验管理后台配置。
//
// 之前的实现会在环境变量缺失时回退到 admin/change_me 与 super_secret_key：
// 前者等于公开账号，后者让任何人都能离线用 HS256 伪造管理员令牌。
func ValidateAdminConfig() error {
	user, pass := adminCredentials()
	secret := adminSecret()
	trimmedUser := strings.TrimSpace(user)
	trimmedPass := strings.TrimSpace(pass)
	trimmedSecret := strings.TrimSpace(secret)

	switch {
	case trimmedUser == "":
		return errors.New("ADMIN_USERNAME 未设置")
	case trimmedPass == "":
		return errors.New("ADMIN_PASSWORD 未设置")
	case isPlaceholderConfigValue(user) || isPlaceholderConfigValue(pass):
		return errors.New("ADMIN_USERNAME/ADMIN_PASSWORD 仍是 .env.example 中的示例占位值")
	case user == defaultAdminUsername && pass == defaultAdminPassword:
		return fmt.Errorf("ADMIN_USERNAME/ADMIN_PASSWORD 仍是示例默认值 %q/%q", defaultAdminUsername, defaultAdminPassword)
	case pass == defaultAdminPassword:
		return fmt.Errorf("ADMIN_PASSWORD 仍是示例默认值 %q", defaultAdminPassword)
	case len(trimmedPass) < minAdminPasswordLength:
		return fmt.Errorf("ADMIN_PASSWORD 至少 %d 个字符", minAdminPasswordLength)
	case trimmedSecret == "":
		return errors.New("ADMIN_JWT_SECRET 未设置")
	case isPlaceholderConfigValue(secret):
		return errors.New("ADMIN_JWT_SECRET 仍是 .env.example 中的示例占位值")
	case secret == defaultAdminJWTSecret:
		return fmt.Errorf("ADMIN_JWT_SECRET 仍是示例默认值 %q", defaultAdminJWTSecret)
	case len(trimmedSecret) < minAdminJWTSecretLen:
		return fmt.Errorf("ADMIN_JWT_SECRET 至少 %d 个字符（建议使用随机值）", minAdminJWTSecretLen)
	}

	return nil
}

func adminTokenTTL() time.Duration {
	ttlStr := os.Getenv("ADMIN_TOKEN_TTL_HOURS")
	if ttlStr == "" {
		ttlStr = "168" // 7 days
	}
	hrs, err := strconv.Atoi(ttlStr)
	if err != nil || hrs <= 0 {
		hrs = 168
	}
	return time.Duration(hrs) * time.Hour
}

// credentialsMatch 用定长比较校验账号密码，避免按字符提前返回带来的时序差异。
func credentialsMatch(givenUser, wantUser, givenPass, wantPass string) bool {
	givenUserSum := sha256.Sum256([]byte(givenUser))
	wantUserSum := sha256.Sum256([]byte(wantUser))
	givenPassSum := sha256.Sum256([]byte(givenPass))
	wantPassSum := sha256.Sum256([]byte(wantPass))

	userOK := subtle.ConstantTimeCompare(givenUserSum[:], wantUserSum[:]) == 1
	passOK := subtle.ConstantTimeCompare(givenPassSum[:], wantPassSum[:]) == 1
	return userOK && passOK
}

// loginRateLimiter 是登录接口的内存限流器。
//
// 之前 /api/v1/admin/login 没有任何限流，可以无限次暴力尝试。
// 这里按来源 IP 统计失败次数，并额外维护一个全局计数，避免攻击者
// 轮换来源 IP 绕过单 IP 限制。
type loginRateLimiter struct {
	mu      sync.Mutex
	entries map[string]*loginAttempt
	global  loginAttempt
	now     func() time.Time
}

type loginAttempt struct {
	failures    int
	windowStart time.Time
	lockedUntil time.Time
}

const (
	loginMaxFailuresPerIP = 5
	loginMaxFailuresTotal = 20
	loginWindow           = 15 * time.Minute
	loginLockout          = 15 * time.Minute
	loginMaxTrackedIPs    = 4096
)

func newLoginRateLimiter() *loginRateLimiter {
	return &loginRateLimiter{
		entries: make(map[string]*loginAttempt),
		now:     time.Now,
	}
}

var adminLoginLimiter = newLoginRateLimiter()

// allow 返回是否允许继续尝试；被锁定时同时返回剩余锁定时间。
func (l *loginRateLimiter) allow(ip string) (bool, time.Duration) {
	l.mu.Lock()
	defer l.mu.Unlock()

	now := l.now()
	if remaining := l.remainingLock(l.global, now); remaining > 0 {
		return false, remaining
	}
	if entry, ok := l.entries[ip]; ok {
		if remaining := l.remainingLock(*entry, now); remaining > 0 {
			return false, remaining
		}
	}
	return true, 0
}

func (l *loginRateLimiter) remainingLock(attempt loginAttempt, now time.Time) time.Duration {
	if attempt.lockedUntil.IsZero() {
		return 0
	}
	if remaining := attempt.lockedUntil.Sub(now); remaining > 0 {
		return remaining
	}
	return 0
}

func (l *loginRateLimiter) recordFailure(ip string) {
	l.mu.Lock()
	defer l.mu.Unlock()

	now := l.now()
	l.global = l.bump(l.global, now, loginMaxFailuresTotal)
	entry, ok := l.entries[ip]
	if !ok {
		l.evictIfNeeded(now)
		entry = &loginAttempt{}
		l.entries[ip] = entry
	}
	*entry = l.bump(*entry, now, loginMaxFailuresPerIP)
}

func (l *loginRateLimiter) bump(attempt loginAttempt, now time.Time, limit int) loginAttempt {
	if attempt.windowStart.IsZero() || now.Sub(attempt.windowStart) > loginWindow {
		attempt = loginAttempt{windowStart: now}
	}
	attempt.failures++
	if attempt.failures >= limit {
		attempt.lockedUntil = now.Add(loginLockout)
	}
	return attempt
}

func (l *loginRateLimiter) reset(ip string) {
	l.mu.Lock()
	defer l.mu.Unlock()

	delete(l.entries, ip)
	l.global = loginAttempt{}
}

// evictIfNeeded 清理过期条目，防止长期运行后 map 无限增长。
func (l *loginRateLimiter) evictIfNeeded(now time.Time) {
	if len(l.entries) < loginMaxTrackedIPs {
		return
	}
	var oldestKey string
	var oldestStart time.Time
	for key, entry := range l.entries {
		expired := now.Sub(entry.windowStart) > loginWindow && now.After(entry.lockedUntil)
		if expired {
			delete(l.entries, key)
			continue
		}
		if oldestKey == "" || entry.windowStart.Before(oldestStart) {
			oldestKey = key
			oldestStart = entry.windowStart
		}
	}
	// 清理过期项后仍达到上限时淘汰最旧条目，保证 map 不会无限增长。
	if len(l.entries) >= loginMaxTrackedIPs && oldestKey != "" {
		delete(l.entries, oldestKey)
	}
}

// clientAddressForLimit 取 TCP 连接来源地址，不信任可伪造的 X-Forwarded-For。
func clientAddressForLimit(c *gin.Context) string {
	raw := strings.TrimSpace(c.Request.RemoteAddr)
	if host, _, err := net.SplitHostPort(raw); err == nil && host != "" {
		return host
	}
	return raw
}

// AdminLoginHandler issues a JWT token on successful credential check.
func AdminLoginHandler(c *gin.Context) {
	// 用真实连接来源而不是 X-Forwarded-For：Gin 默认信任所有代理，
	// 伪造该头就能不断更换限流键。
	ip := clientAddressForLimit(c)
	if allowed, retryAfter := adminLoginLimiter.allow(ip); !allowed {
		seconds := int(retryAfter.Seconds())
		if seconds < 1 {
			seconds = 1
		}
		c.Header("Retry-After", strconv.Itoa(seconds))
		c.JSON(http.StatusTooManyRequests, gin.H{"error": "登录尝试过于频繁，请稍后再试"})
		return
	}

	var req struct {
		Username string `json:"username"`
		Password string `json:"password"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	u, p := adminCredentials()
	// 启动校验已保证 u/p 非空；这里再兜一层，避免运行期配置被清空后空凭据通过。
	if u == "" || p == "" || !credentialsMatch(req.Username, u, req.Password, p) {
		adminLoginLimiter.recordFailure(ip)
		c.JSON(http.StatusUnauthorized, gin.H{"error": "用户名或密码错误"})
		return
	}
	adminLoginLimiter.reset(ip)

	ttl := adminTokenTTL()
	now := nowUTC()
	claims := AdminClaims{
		Username: u,
		RegisteredClaims: jwt.RegisteredClaims{
			Subject:   "admin",
			IssuedAt:  jwt.NewNumericDate(now),
			ExpiresAt: jwt.NewNumericDate(now.Add(ttl)),
		},
	}

	token := jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
	signed, err := token.SignedString([]byte(adminSecret()))
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "生成令牌失败"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"token": signed, "expires_at": claims.ExpiresAt.Time})
}

// AdminAuthMiddleware validates JWT in Authorization: Bearer <token>
func AdminAuthMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		auth := c.GetHeader("Authorization")
		if !strings.HasPrefix(auth, "Bearer ") {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "未授权"})
			return
		}
		tokenStr := strings.TrimPrefix(auth, "Bearer ")

		token, err := jwt.ParseWithClaims(tokenStr, &AdminClaims{}, func(token *jwt.Token) (interface{}, error) {
			// 只接受 HMAC 系列算法，避免 alg 被换成其它类型时仍走到本密钥。
			if _, ok := token.Method.(*jwt.SigningMethodHMAC); !ok {
				return nil, fmt.Errorf("unexpected signing method: %v", token.Header["alg"])
			}
			return []byte(adminSecret()), nil
		})
		if err != nil || !token.Valid {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "令牌无效"})
			return
		}
		claims, ok := token.Claims.(*AdminClaims)
		if !ok || claims.Subject != "admin" {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "令牌无效"})
			return
		}
		// Attach username for downstream usage
		c.Set("admin_username", claims.Username)
		c.Next()
	}
}
