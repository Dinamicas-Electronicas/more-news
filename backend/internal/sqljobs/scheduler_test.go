// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package sqljobs

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestTranslationJobsUseWorkerTargetLanguages(t *testing.T) {
	t.Setenv("TARGET_LANGS", " es, , fr ")
	for _, job := range DefaultJobs() {
		if job.Flag != "sql_translation_scheduler" {
			continue
		}
		if len(job.Args) != 1 || !strings.Contains(job.SQL, "$1::text[]") {
			t.Fatalf("job does not bind target languages: %s", job.SQL)
		}
		langs, ok := job.Args[0].([]string)
		if !ok || !slices.Equal(langs, []string{"es", "fr"}) {
			t.Fatalf("unexpected target languages: %v", job.Args[0])
		}
	}
}

// Sin TARGET_LANGS hay que enviar NULL, no un array vacio: la funcion SQL solo
// cae en idiomas_disponibles cuando el parametro es NULL.
func TestTranslationJobsWithoutTargetLanguagesPassNull(t *testing.T) {
	t.Setenv("TARGET_LANGS", " , ")
	jobs := DefaultJobs()
	found := 0
	for _, job := range jobs {
		if job.Flag != "sql_translation_scheduler" {
			continue
		}
		found++
		if len(job.Args) != 1 || job.Args[0] != nil {
			t.Fatalf("esperaba NULL como idiomas, got %v", job.Args)
		}
	}
	if found == 0 {
		t.Fatal("no se encontraron trabajos de traduccion")
	}
}

func TestLockKeyStableAndPositive(t *testing.T) {
	a := LockKey("SELECT analytics.refresh_entity_cooccurrences()")
	b := LockKey("SELECT analytics.refresh_entity_cooccurrences()")
	if a != b {
		t.Fatalf("LockKey no es determinista: %d != %d", a, b)
	}
	if a < 0 {
		t.Fatalf("LockKey debe ser positivo, got %d", a)
	}
	if a == LockKey("otra cosa") {
		t.Fatal("LockKey colisiona para nombres distintos")
	}
}

func TestClampInterval(t *testing.T) {
	cases := []struct {
		in, want time.Duration
	}{
		{0, 10 * time.Second},
		{-5 * time.Minute, 10 * time.Second},
		{time.Second, 10 * time.Second},
		{30 * time.Second, 30 * time.Second},
		{90 * time.Minute, 90 * time.Minute},
	}
	for _, c := range cases {
		if got := ClampInterval(c.in); got != c.want {
			t.Errorf("ClampInterval(%v) = %v, want %v", c.in, got, c.want)
		}
	}
}

func TestEnabledFromRows(t *testing.T) {
	got := EnabledFromRows([]string{"sql_cooccurrences", "billing_enabled"})
	if !got["sql_cooccurrences"] || !got["billing_enabled"] {
		t.Fatalf("faltan claves activas: %v", got)
	}
	if got["watchlists_enabled"] {
		t.Fatal("no debe activar claves ausentes")
	}
	if len(got) != 2 {
		t.Fatalf("esperaba 2 claves, got %d", len(got))
	}
}

func TestDefaultJobsAreDeclared(t *testing.T) {
	jobs := DefaultJobs()
	if len(jobs) == 0 {
		t.Fatal("DefaultJobs no puede estar vacio")
	}
	for _, j := range jobs {
		if j.Flag == "" || j.SQL == "" || j.Description == "" {
			t.Fatalf("trabajo incompleto: %+v", j)
		}
	}

	byFlag := map[string][]Job{}
	for _, j := range jobs {
		byFlag[j.Flag] = append(byFlag[j.Flag], j)
	}

	// F2.1 y F2.2.
	if len(byFlag["sql_cooccurrences"]) != 1 ||
		!strings.Contains(byFlag["sql_cooccurrences"][0].SQL, "refresh_entity_cooccurrences") {
		t.Fatalf("trabajo de cooccurrences inesperado: %+v", byFlag["sql_cooccurrences"])
	}
	if len(byFlag["sql_related"]) != 1 ||
		!strings.Contains(byFlag["sql_related"][0].SQL, "refresh_related_noticias") {
		t.Fatalf("trabajo de related inesperado: %+v", byFlag["sql_related"])
	}

	// F2.3: ruta rapida, catch-up y requeue, con sus intervalos.
	tr := byFlag["sql_translation_scheduler"]
	if len(tr) != 3 {
		t.Fatalf("esperaba 3 trabajos de traduccion, hay %d", len(tr))
	}
	var fast, catchup, requeue bool
	for _, j := range tr {
		if strings.Contains(j.SQL, "'created_at'") && j.Interval == 30*time.Second {
			fast = true
		}
		if strings.Contains(j.SQL, "'updated_at'") && j.Interval >= time.Hour {
			catchup = true
		}
		if strings.Contains(j.SQL, "requeue_incomplete_translations") && j.Interval > 0 {
			requeue = true
		}
	}
	if !fast || !catchup || !requeue {
		t.Fatalf("faltan rutas del scheduler (fast=%v catchup=%v requeue=%v)", fast, catchup, requeue)
	}
}

func TestDefaultJobsRespectEnv(t *testing.T) {
	t.Setenv("SCHEDULER_BATCH", "123")
	t.Setenv("SCHEDULER_LOOKBACK_MINUTES", "45")
	for _, j := range DefaultJobs() {
		if strings.Contains(j.SQL, "'created_at'") {
			if !strings.Contains(j.SQL, "123") || !strings.Contains(j.SQL, "45 minutes") {
				t.Fatalf("no respeta el entorno: %s", j.SQL)
			}
			return
		}
	}
	t.Fatal("no se encontro la ruta rapida")
}

func TestIsMissingRelation(t *testing.T) {
	if !isMissingRelation(&pgconn.PgError{Code: "42P01"}) {
		t.Error("42P01 (undefined_table) debe considerarse tabla ausente")
	}
	if !isMissingRelation(&pgconn.PgError{Code: "3F000"}) {
		t.Error("3F000 (invalid_schema) debe considerarse ausente")
	}
	if !isMissingRelation(&pgconn.PgError{Code: "42883"}) {
		t.Error("42883 (undefined_function) debe considerarse ausente")
	}
	if isMissingRelation(&pgconn.PgError{Code: "23505"}) {
		t.Error("un error de unicidad no es una tabla ausente")
	}
	if isMissingRelation(errors.New("boom")) {
		t.Error("un error generico no es una tabla ausente")
	}
}
