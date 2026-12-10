package webui

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"testing/fstest"

	"github.com/gin-gonic/gin"
)

func TestRegisterServesSPAAndPreservesNotFound(t *testing.T) {
	previousAssets := assets
	t.Cleanup(func() { assets = previousAssets })
	assets = fstest.MapFS{
		"index.html":    {Data: []byte("<html>More News</html>")},
		"assets/app.js": {Data: []byte("/* More News */")},
	}
	router := gin.New()
	Register(router)

	for _, test := range []struct {
		path   string
		status int
		cache  string
	}{
		{"/", http.StatusOK, "no-store"},
		{"/news/123", http.StatusOK, "no-store"},
		{"/assets/app.js", http.StatusOK, "public, max-age=31536000, immutable"},
		{"/assets/missing.js", http.StatusNotFound, ""},
		{"/api/missing", http.StatusNotFound, ""},
		{"/ws/worker", http.StatusNotFound, ""},
	} {
		t.Run(test.path, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodGet, test.path, nil)
			request.Header.Set("Accept", "text/html")
			response := httptest.NewRecorder()
			router.ServeHTTP(response, request)
			if got := response.Header().Get("Cache-Control"); response.Code != test.status || got != test.cache {
				t.Fatalf("got status %d and cache %q, want %d and %q", response.Code, got, test.status, test.cache)
			}
		})
	}
}
