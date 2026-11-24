// RSS2 — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package workers

import (
	"context"
	"fmt"
	"net/url"
	"os"
	"strconv"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/rss2/backend/internal/db"
)

type Config struct {
	Host     string
	Port     int
	DBName   string
	User     string
	Password string
}

func LoadDBConfig() *Config {
	return &Config{
		Host:     getEnv("DB_HOST", "localhost"),
		Port:     getEnvInt("DB_PORT", 5432),
		DBName:   getEnv("DB_NAME", "rss"),
		User:     getEnv("DB_USER", "rss"),
		Password: getEnv("DB_PASS", "rss"),
	}
}

func Connect(cfg *Config) error {
	// El contenedor backend solo recibe DATABASE_URL (ver docker-compose.yml);
	// los demás workers reciben DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS. Si no
	// hay DB_HOST se usa la URL tal cual, para que las tools de un solo uso
	// (p.ej. /sanitize) funcionen dentro de esa misma imagen.
	if os.Getenv("DB_HOST") == "" {
		if databaseURL := os.Getenv("DATABASE_URL"); databaseURL != "" {
			if err := db.Connect(databaseURL); err != nil {
				return err
			}
			return db.HealthCheck(context.Background())
		}
	}
	if cfg == nil {
		cfg = LoadDBConfig()
	}
	// Los workers solo reciben DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS por
	// env (ver docker-compose.yml); aquí se construye el DSN y se crea el
	// pool compartido. Sin esto el pool queda nil y todos los workers
	// mueren con "database pool not initialized".
	u := &url.URL{
		Scheme: "postgres",
		User:   url.UserPassword(cfg.User, cfg.Password),
		Host:   fmt.Sprintf("%s:%d", cfg.Host, cfg.Port),
		Path:   "/" + cfg.DBName,
	}
	q := u.Query()
	q.Set("sslmode", "disable")
	u.RawQuery = q.Encode()
	if err := db.Connect(u.String()); err != nil {
		return err
	}
	return db.HealthCheck(context.Background())
}

func GetPool() *pgxpool.Pool {
	return db.GetPool()
}

func Close() {
	// No-op: main db package manages the pool
}

func HealthCheck(ctx context.Context) error {
	return db.HealthCheck(ctx)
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

// HealthAddr es la direccion del servidor de salud del worker.
//
// En Docker cada worker vive en su propio contenedor y puede usar :8080. En la
// instalacion Windows varios workers comparten host, asi que el instalador les
// asigna un WORKER_HEALTH_PORT distinto. "0" desactiva el servidor.
func HealthAddr() string {
	port := os.Getenv("WORKER_HEALTH_PORT")
	if port == "" {
		port = "8080"
	}
	// En Windows varios workers comparten host y SERVER_HOST=127.0.0.1 evita
	// publicar los puertos de salud en la LAN. En Docker queda vacio (":8080").
	return os.Getenv("SERVER_HOST") + ":" + port
}

// HealthEnabled indica si el worker debe abrir el servidor de salud.
func HealthEnabled() bool {
	return os.Getenv("WORKER_HEALTH_PORT") != "0"
}
