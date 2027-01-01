package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/DATA-DOG/go-sqlmock"
	"github.com/gin-gonic/gin"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"gorm.io/gorm"
)

func newVersionTestContext(t *testing.T, method, target string, body interface{}) (*gin.Context, *httptest.ResponseRecorder) {
	t.Helper()

	var reader *bytes.Buffer
	if body != nil {
		payload, err := json.Marshal(body)
		require.NoError(t, err)
		reader = bytes.NewBuffer(payload)
	} else {
		reader = bytes.NewBuffer(nil)
	}

	req, err := http.NewRequest(method, target, reader)
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	c, _ := gin.CreateTestContext(w)
	c.Request = req
	return c, w
}

const testWebhookSecret = "test-webhook-secret-0123456789"

func TestValidateWebhookConfigRequiresSecret(t *testing.T) {
	t.Setenv("GITHUB_WEBHOOK_SECRET", "")
	require.Error(t, ValidateWebhookConfig())

	t.Setenv("GITHUB_WEBHOOK_SECRET", "   ")
	require.Error(t, ValidateWebhookConfig())

	t.Setenv("GITHUB_WEBHOOK_SECRET", "replace_with_random_webhook_secret")
	require.Error(t, ValidateWebhookConfig())

	t.Setenv("GITHUB_WEBHOOK_SECRET", "your_github_webhook_secret")
	require.Error(t, ValidateWebhookConfig())

	t.Setenv("GITHUB_WEBHOOK_SECRET", testWebhookSecret)
	require.NoError(t, ValidateWebhookConfig())
}

func TestUpdateVersionRejectsMissingOrWrongSecret(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", testWebhookSecret)

	db, _, cleanup := newMockGormDB(t)
	defer cleanup()
	service := NewVersionService(db)

	body := map[string]interface{}{
		"version":       "2.0.0",
		"release_notes": "Release notes",
		"download_url":  "https://example.com/releases/tag/v2.0.0",
	}

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", body)
	service.UpdateVersion(c)
	require.Equal(t, http.StatusUnauthorized, w.Code, w.Body.String())

	c, w = newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", body)
	c.Request.Header.Set("X-Webhook-Secret", "wrong-secret")
	service.UpdateVersion(c)
	require.Equal(t, http.StatusUnauthorized, w.Code, w.Body.String())

	// 查询参数不再被接受，避免密钥进入访问日志。
	c, w = newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update?token="+testWebhookSecret, body)
	service.UpdateVersion(c)
	require.Equal(t, http.StatusUnauthorized, w.Code, w.Body.String())
}

func TestUpdateVersionRejectsWhenSecretUnconfigured(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", "")

	db, _, cleanup := newMockGormDB(t)
	defer cleanup()
	service := NewVersionService(db)

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", map[string]interface{}{
		"version":      "2.0.0",
		"download_url": "https://example.com/releases/tag/v2.0.0",
	})
	service.UpdateVersion(c)

	require.Equal(t, http.StatusServiceUnavailable, w.Code, w.Body.String())
}

func TestUpdateVersionRejectsPlaceholderSecret(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", "replace_with_random_webhook_secret")

	db, _, cleanup := newMockGormDB(t)
	defer cleanup()
	service := NewVersionService(db)

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", map[string]interface{}{
		"version":      "2.0.0",
		"download_url": "https://example.com/releases/tag/v2.0.0",
	})
	c.Request.Header.Set("X-Webhook-Secret", "replace_with_random_webhook_secret")
	service.UpdateVersion(c)

	require.Equal(t, http.StatusServiceUnavailable, w.Code, w.Body.String())
}

func TestUpdateVersionAcceptsBearerToken(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", testWebhookSecret)

	db, mock, cleanup := newMockGormDB(t)
	defer cleanup()
	service := NewVersionService(db)

	const (
		releaseURL  = "https://example.com/releases/tag/v2.0.0"
		versionName = "2.0.0"
	)

	mock.ExpectBegin()
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs(false, sqlmock.AnyArg(), true).
		WillReturnResult(sqlmock.NewResult(0, 0))
	mock.ExpectQuery(`SELECT \* FROM "app_versions" WHERE version = \$1 ORDER BY "app_versions"."id" LIMIT \$2`).
		WithArgs(versionName, 1).
		WillReturnError(gorm.ErrRecordNotFound)
	mock.ExpectQuery(`INSERT INTO "app_versions"`).
		WillReturnRows(sqlmock.NewRows([]string{"id"}).AddRow(1))
	mock.ExpectCommit()

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", map[string]interface{}{
		"version":       versionName,
		"release_notes": "Release notes",
		"download_url":  releaseURL,
	})
	c.Request.Header.Set("Authorization", "Bearer "+testWebhookSecret)
	service.UpdateVersion(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
}

func TestUpdateVersionStoresWindowsMetadataForNewVersion(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", testWebhookSecret)

	db, mock, cleanup := newMockGormDB(t)
	defer cleanup()

	service := NewVersionService(db)
	hash := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

	const (
		releaseURL  = "https://example.com/releases/tag/v2.0.0"
		androidURL  = "https://example.com/download/pt_mate.apk"
		windowsURL  = "https://example.com/download/pt_mate.exe"
		versionName = "2.0.0"
	)

	mock.ExpectBegin()
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs(false, sqlmock.AnyArg(), true).
		WillReturnResult(sqlmock.NewResult(0, 0))
	mock.ExpectQuery(`SELECT \* FROM "app_versions" WHERE version = \$1 ORDER BY "app_versions"."id" LIMIT \$2`).
		WithArgs(versionName, 1).
		WillReturnError(gorm.ErrRecordNotFound)
	mock.ExpectQuery(`INSERT INTO "app_versions"`).
		WithArgs(versionName, "Release notes", releaseURL, androidURL, windowsURL, hash, true, false, true, sqlmock.AnyArg(), sqlmock.AnyArg()).
		WillReturnRows(sqlmock.NewRows([]string{"id"}).AddRow(1))
	mock.ExpectCommit()

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", map[string]interface{}{
		"version":              versionName,
		"release_notes":        "Release notes",
		"download_url":         releaseURL,
		"android_download_url": androidURL,
		"windows_download_url": windowsURL,
		"windows_sha256":       hash,
	})
	c.Request.Header.Set("X-Webhook-Secret", testWebhookSecret)
	service.UpdateVersion(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
	assert.Contains(t, w.Body.String(), "Version updated successfully")
}

func TestUpdateVersionPreservesWindowsMetadataForExistingVersionWhenOmitted(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", testWebhookSecret)

	db, mock, cleanup := newMockGormDB(t)
	defer cleanup()

	service := NewVersionService(db)
	hash := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	existingCreatedAt := time.Now().Add(-24 * time.Hour)

	const (
		releaseURL  = "https://example.com/releases/tag/v2.0.0"
		androidURL  = "https://example.com/download/pt_mate.apk"
		windowsURL  = "https://example.com/download/pt_mate.exe"
		versionName = "2.0.0"
	)

	mock.ExpectBegin()
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs(false, sqlmock.AnyArg(), true).
		WillReturnResult(sqlmock.NewResult(0, 0))
	mock.ExpectQuery(`SELECT \* FROM "app_versions" WHERE version = \$1 ORDER BY "app_versions"."id" LIMIT \$2`).
		WithArgs(versionName, 1).
		WillReturnRows(sqlmock.NewRows([]string{
			"id", "version", "release_notes", "download_url", "android_download_url",
			"windows_download_url", "windows_sha256", "is_latest", "is_beta", "is_published",
			"created_at", "updated_at",
		}).AddRow(
			7, versionName, "Old notes", releaseURL, androidURL,
			windowsURL, hash, false, false, true,
			existingCreatedAt, existingCreatedAt,
		))
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs(versionName, "Updated notes", releaseURL, androidURL, windowsURL, hash, true, false, true, sqlmock.AnyArg(), sqlmock.AnyArg(), 7).
		WillReturnResult(sqlmock.NewResult(0, 1))
	mock.ExpectCommit()

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", map[string]interface{}{
		"version":              versionName,
		"release_notes":        "Updated notes",
		"download_url":         releaseURL,
		"android_download_url": androidURL,
	})
	c.Request.Header.Set("X-Webhook-Secret", testWebhookSecret)
	service.UpdateVersion(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
	assert.Contains(t, w.Body.String(), "Version updated successfully")
}

func TestAdminUpdateVersionUpdatesWindowsMetadata(t *testing.T) {
	gin.SetMode(gin.TestMode)

	db, mock, cleanup := newMockGormDB(t)
	defer cleanup()

	service := NewVersionService(db)
	createdAt := time.Now().Add(-24 * time.Hour)
	updatedAt := time.Now().Add(-time.Hour)
	newHash := "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
	newWindowsURL := "https://example.com/download/pt_mate-2.0.0.exe"

	mock.ExpectBegin()
	mock.ExpectQuery(`SELECT \* FROM "app_versions" WHERE "app_versions"."id" = \$1 ORDER BY "app_versions"."id" LIMIT \$2`).
		WithArgs("7", 1).
		WillReturnRows(sqlmock.NewRows([]string{
			"id", "version", "release_notes", "download_url", "android_download_url",
			"windows_download_url", "windows_sha256", "is_latest", "is_beta", "is_published",
			"created_at", "updated_at",
		}).AddRow(
			7, "2.0.0", "Notes", "https://example.com/releases/tag/v2.0.0", "https://example.com/download/pt_mate.apk",
			"https://old.example.com/pt_mate.exe", "oldhash", false, false, true,
			createdAt, updatedAt,
		))
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs("2.0.0", "Notes", "https://example.com/releases/tag/v2.0.0", "https://example.com/download/pt_mate.apk", newWindowsURL, newHash, false, false, true, sqlmock.AnyArg(), sqlmock.AnyArg(), 7).
		WillReturnResult(sqlmock.NewResult(0, 1))
	mock.ExpectCommit()

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/admin/versions/7", map[string]interface{}{
		"windows_download_url": newWindowsURL,
		"windows_sha256":       newHash,
	})
	c.Params = gin.Params{{Key: "id", Value: "7"}}
	service.AdminUpdateVersion(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
	assert.Contains(t, w.Body.String(), "Version updated successfully")
}
