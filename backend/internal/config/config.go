// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package config

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

type Config struct {
	ServerPort string
	// ServerHost es la interfaz de escucha. Por defecto solo loopback: el API
	// y la SPA se sirven en el propio equipo (systemd en Linux, servicios de
	// Windows). Para exponerlo en la LAN hay que fijarlo explícitamente.
	ServerHost         string
	DatabaseURL        string
	RedisURL           string
	SecretKey          string
	JWTExpiration      time.Duration
	TranslationURL     string
	OllamaURL          string
	EmbeddingsURL      string
	SpacyURL           string
	DefaultLang        string
	NewsPerPage        int
	RateLimitPerMinute int
	// PGBinDir apunta a la carpeta con pg_dump/psql (instalacion Windows
	// empaqueta PostgreSQL en <app>\pgsql\bin). Vacio: se busca en PATH y
	// junto al ejecutable.
	PGBinDir       string
	WikiImagesPath string
	AllowedOrigins string

	// Subsistema de sintesis de voz (TTS).
	TTSURL            string
	TTSAPIKey         string
	TTSEngine         string
	TTSAudioPath      string
	TTSMaxScriptChars int
	TTSMaxAttempts    int
}

// Load construye la configuracion leyendo el entorno (y, en Windows, el
// fichero more-news.env). La usan los `main` y los tests; el codigo que atiende
// peticiones debe usar Get, que la cachea.
func Load() *Config {
	// Instalacion nativa: la configuracion viaja en more-news.env junto al .exe en
	// Windows, o en /etc/more-news/more-news.env en Linux.
	loadEnvFile()

	secretKey := os.Getenv("SECRET_KEY")
	if secretKey == "" {
		panic("SECRET_KEY environment variable is required")
	}

	allowedOrigins := os.Getenv("ALLOWED_ORIGINS")
	if allowedOrigins == "" {
		allowedOrigins = "http://localhost:5173,http://localhost:3000"
	}

	// Redis es opcional: por defecto la cache es en memoria. Si se define
	// REDIS_URL se usa Redis; REDIS_URL="" lo desactiva explícitamente.
	redisURL := ""
	if v, ok := os.LookupEnv("REDIS_URL"); ok {
		redisURL = v
	}

	dataDir := getEnv("MORENEWS_DATA_DIR", "")
	wikiDefault := filepath.Join("data", "wiki_images")
	ttsDefault := filepath.Join("data", "tts_audio")
	if dataDir != "" {
		wikiDefault = filepath.Join(dataDir, "wiki_images")
		ttsDefault = filepath.Join(dataDir, "tts_audio")
	}

	return &Config{
		ServerPort:         getEnv("SERVER_PORT", "8080"),
		ServerHost:         getEnv("SERVER_HOST", "127.0.0.1"),
		DatabaseURL:        getEnv("DATABASE_URL", "postgres://morenews:morenews@127.0.0.1:5432/morenews"),
		RedisURL:           redisURL,
		SecretKey:          secretKey,
		JWTExpiration:      getEnvDuration("JWT_EXPIRATION", 24*time.Hour),
		TranslationURL:     getEnv("TRANSLATION_URL", "http://127.0.0.1:7790"),
		OllamaURL:          getEnv("OLLAMA_URL", "http://127.0.0.1:11434"),
		EmbeddingsURL:      getEnv("EMBEDDINGS_URL", "http://127.0.0.1:6000"),
		SpacyURL:           getEnv("SPACY_URL", "http://127.0.0.1:8000"),
		DefaultLang:        getEnv("DEFAULT_LANG", "es"),
		NewsPerPage:        getEnvInt("NEWS_PER_PAGE", 30),
		RateLimitPerMinute: getEnvInt("RATE_LIMIT_PER_MINUTE", 300),
		PGBinDir:           getEnv("PG_BIN_DIR", ""),
		WikiImagesPath:     getEnv("WIKI_IMAGES_PATH", wikiDefault),
		AllowedOrigins:     allowedOrigins,
		TTSURL:             getEnv("TTS_URL", "http://127.0.0.1:7000"),
		TTSAPIKey:          getEnv("TTS_API_KEY", ""),
		TTSEngine:          getEnv("TTS_ENGINE", "chatterbox"),
		TTSAudioPath:       getEnv("TTS_AUDIO_PATH", ttsDefault),
		TTSMaxScriptChars:  getEnvInt("TTS_MAX_SCRIPT_CHARS", 8000),
		TTSMaxAttempts:     getEnvInt("TTS_MAX_ATTEMPTS", 2),
	}
}

var (
	defaultOnce sync.Once
	defaultCfg  *Config
)

// Get devuelve la configuracion cacheada del proceso. Los handlers la usan en
// cada peticion: Load() lee el entorno y, en Windows, el fichero more-news.env del
// disco, asi que llamarlo por peticion es caro y puede paniquear si el proceso
// no tiene SECRET_KEY. Los `main` y los tests siguen usando Load().
func Get() *Config {
	defaultOnce.Do(func() { defaultCfg = Load() })
	return defaultCfg
}

// loadEnvFile carga KEY=VALUE desde MORENEWS_ENV_FILE o, si no esta definida,
// desde un more-news.env junto al ejecutable. No pisa variables ya presentes.
func loadEnvFile() {
	path := os.Getenv("MORENEWS_ENV_FILE")
	if path == "" {
		exe, err := os.Executable()
		if err != nil {
			return
		}
		candidate := filepath.Join(filepath.Dir(exe), "more-news.env")
		if _, err := os.Stat(candidate); err != nil {
			return
		}
		path = candidate
	}

	data, err := os.ReadFile(path)
	if err != nil {
		return
	}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		key, value, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		key = strings.TrimSpace(key)
		value = strings.Trim(strings.TrimSpace(value), `"'`)
		if key == "" {
			continue
		}
		if _, exists := os.LookupEnv(key); !exists {
			_ = os.Setenv(key, value)
		}
	}
}

func getEnvBool(key string, defaultValue bool) bool {
	if value := os.Getenv(key); value != "" {
		if b, err := strconv.ParseBool(value); err == nil {
			return b
		}
	}
	return defaultValue
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}

func getEnvInt(key string, defaultValue int) int {
	if value := os.Getenv(key); value != "" {
		if intVal, err := strconv.Atoi(value); err == nil {
			return intVal
		}
	}
	return defaultValue
}

func getEnvDuration(key string, defaultValue time.Duration) time.Duration {
	if value := os.Getenv(key); value != "" {
		if duration, err := time.ParseDuration(value); err == nil {
			return duration
		}
	}
	return defaultValue
}
