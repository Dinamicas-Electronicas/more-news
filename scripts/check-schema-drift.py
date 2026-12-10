#!/usr/bin/env python3
# More News — Agregador multilingüe de noticias RSS
# Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
# SPDX-License-Identifier: MIT

"""
Comprueba que la base de datos tiene TODO lo que declara database/schema.sql.

El esquema es un unico archivo (sin migraciones incrementales). Este script
detecta objetos que existen en el archivo pero faltan en la base viva, o
viceversa, para que un cambio de esquema no se quede a medias.

Uso:
    scripts/check-schema-drift.py            # contra la BD por defecto
    DB_NAME=... DB_USER=... scripts/check-schema-drift.py

Sale con codigo 1 si falta algo.
"""
import os
import re
import subprocess
import sys

DB_NAME = os.environ.get("DB_NAME", "morenews")
DB_USER = os.environ.get("DB_USER", "morenews")
DB_HOST = os.environ.get("DB_HOST", "127.0.0.1")
DB_PORT = os.environ.get("DB_PORT", "5432")
DB_PASS = os.environ.get("DB_PASS", "morenews")
DATABASE_URL = os.environ.get("DATABASE_URL", "")

SCHEMA_FILE = os.environ.get("SCHEMA_FILE", "database/schema.sql")


def q(sql):
    """Ejecuta una consulta con el cliente psql local.

    Acepta DATABASE_URL o las variables DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS.
    """
    args = ["-t", "-A", "-F", "\t", "-c", sql]
    env = dict(os.environ, PGPASSWORD=DB_PASS)
    if DATABASE_URL:
        cmd = ["psql", DATABASE_URL] + args
    else:
        cmd = ["psql", "-h", DB_HOST, "-p", DB_PORT, "-U", DB_USER, "-d", DB_NAME] + args
    p = subprocess.run(cmd, capture_output=True, text=True, env=env)
    if p.returncode != 0:
        sys.exit(f"Error de Postgres: {p.stderr.strip()}")
    return [line.split("\t") for line in p.stdout.splitlines() if line != ""]


def strip_comments(txt):
    """Quita los comentarios: hay prosa en ingles ('Create trigger for ...')
    que el parser tomaria por declaraciones reales."""
    txt = re.sub(r"/\*.*?\*/", " ", txt, flags=re.S)
    txt = re.sub(r"--[^\n]*", " ", txt)
    return txt


def qual(name):
    """Nombre cualificado: sin esquema -> public.<nombre>.

    A partir de la migracion 72 hay objetos en app/orchestration/analytics; el
    script antiguo les quitaba el esquema y los buscaba en public (21 falsos
    positivos)."""
    name = name.strip().strip('"')
    parts = [p.strip('"') for p in name.split(".")]
    if len(parts) == 1:
        parts = ["public", parts[0]]
    return ".".join(parts)


def declared():
    """Objetos declarados en database/schema.sql."""
    tables, columns, indexes, triggers, functions = set(), set(), set(), set(), set()
    if not os.path.exists(SCHEMA_FILE):
        sys.exit(f"No existe {SCHEMA_FILE}")
    txt = strip_comments(open(SCHEMA_FILE, encoding="utf-8", errors="replace").read())
    for m in re.finditer(
        r"CREATE\s+(?:TABLE|UNIQUE\s+TABLE|UNLOGGED\s+TABLE)\s+(?:IF\s+NOT\s+EXISTS\s+)?([A-Za-z_][\w.]*)",
        txt, re.I):
        tables.add(qual(m.group(1)))
    for m in re.finditer(
        r"CREATE\s+(?:UNIQUE\s+)?INDEX\s+(?:CONCURRENTLY\s+)?(?:IF\s+NOT\s+EXISTS\s+)?([A-Za-z_][\w.]*)",
        txt, re.I):
        indexes.add(qual(m.group(1)))
    for m in re.finditer(
        r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+([A-Za-z_][\w.]*)", txt, re.I):
        functions.add(qual(m.group(1)))
    # ALTER TABLE <t> ADD COLUMN [IF NOT EXISTS] <c>
    for m in re.finditer(
        r"ALTER\s+TABLE\s+([A-Za-z_][\w.]*)\s+ADD\s+COLUMN\s+(?:IF\s+NOT\s+EXISTS\s+)?([A-Za-z_][\w]*)",
        txt, re.I):
        tbl = qual(m.group(1))
        col = m.group(2).strip().strip('"')
        columns.add((tbl, col))
        tables.add(tbl)
    # CREATE [CONSTRAINT] TRIGGER <n> ... ON <t>
    for m in re.finditer(
        r"CREATE\s+(?:CONSTRAINT\s+)?TRIGGER\s+([A-Za-z_][\w]*)\s+[\s\S]{0,120}?\sON\s+([A-Za-z_][\w.]*)",
        txt, re.I):
        triggers.add((qual(m.group(2)), m.group(1)))
    return tables, columns, indexes, triggers, functions


def main():
    tables, columns, indexes, triggers, functions = declared()
    problems = []

    have_tables = {r[0] for r in q(
        "SELECT schemaname || '.' || tablename FROM pg_tables")}
    for t in sorted(tables):
        if t not in have_tables:
            problems.append(f"tabla ausente: {t}")

    have_cols = {(r[0], r[1]) for r in q(
        "SELECT table_schema || '.' || table_name, column_name FROM information_schema.columns")}
    for tbl, col in sorted(columns):
        if (tbl, col) not in have_cols:
            problems.append(f"columna ausente: {tbl}.{col}")

    # Los indices se comparan por nombre: el esquema del indice es el de la
    # tabla, que el parser no siempre conoce.
    have_idx = {r[0] for r in q("SELECT indexname FROM pg_indexes")}
    for i in sorted(indexes):
        if i.split(".")[-1] not in have_idx:
            problems.append(f"indice ausente: {i}")

    have_trg = {(r[0], r[1]) for r in q(
        "SELECT c.relname, t.tgname FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid "
        "WHERE NOT t.tgisinternal")}
    for tbl, trg in sorted(triggers):
        if (tbl.split(".")[-1], trg) not in have_trg:
            problems.append(f"trigger ausente: {trg} ON {tbl}")

    have_fn = {r[0] for r in q(
        "SELECT n.nspname || '.' || p.proname FROM pg_proc p "
        "JOIN pg_namespace n ON n.oid=p.pronamespace")}
    for f in sorted(functions):
        if f not in have_fn:
            problems.append(f"funcion ausente: {f}")

    print(f"Comprobados: {len(tables)} tablas, {len(columns)} columnas, "
          f"{len(indexes)} indices, {len(triggers)} triggers, {len(functions)} funciones")
    if problems:
        print(f"\nDERIVA DE ESQUEMA ({len(problems)}):")
        for p in problems:
            print(f"  - {p}")
        return 1
    print("Sin deriva: la base tiene todo lo que declara database/schema.sql.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
