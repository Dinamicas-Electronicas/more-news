// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package workers

import (
	"context"
	"fmt"
	"net/url"
	"os"
	"strconv"

	"github.com/Dinamicas-Electronicas/more-news/backend/internal/db"
	"github.com/jackc/pgx/v5/pgxpool"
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
		DBName:   getEnv("DB_NAME", "morenews"),
		User:     getEnv("DB_USER", "morenews"),
		Password: getEnv("DB_PASS", "morenews"),
	}
}

func Connect(cfg *Config) error {
	// Los workers reciben DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS. Si no hay
	// DB_HOST se usa DATABASE_URL tal cual, para herramientas de un solo uso
	// (p.ej. sanitize) que solo reciben la URL.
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
	// Se construye el DSN y se crea el pool compartido. Sin esto el pool queda
	// nil y todos los workers mueren con "database pool not initialized".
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
// Cada worker es un proceso independiente que comparte host con los demas, asi
// que necesita un WORKER_HEALTH_PORT distinto. Sin puerto definido el servidor
// queda desactivado: un valor por defecto (:8080) chocaria con el API.
func HealthAddr() string {
	port := os.Getenv("WORKER_HEALTH_PORT")
	if port == "" || port == "0" {
		return ""
	}
	host := os.Getenv("SERVER_HOST")
	if host == "" {
		host = "127.0.0.1"
	}
	return host + ":" + port
}

// HealthEnabled indica si el worker debe abrir el servidor de salud.
func HealthEnabled() bool {
	port := os.Getenv("WORKER_HEALTH_PORT")
	return port != "" && port != "0"
}
