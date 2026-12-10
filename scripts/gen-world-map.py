#!/usr/bin/env python3
"""Genera frontend/src/components/ui/worldMapPaths.ts (mapa mundial SVG).

Fuente: Natural Earth 110m admin-0 countries (dominio público), con los
nombres en español (NAME_ES) y el código ISO 3166-1 alfa-2 (ISO_A2_EH).

El mapa se proyecta en equirectangular recortado a [-56°, 84°] de latitud
(fuera queda la Antártida, que en esta proyección ocupa media pantalla) y se
simplifica con Ramer-Douglas-Peucker. El resultado son ~80 KB de path data,
suficiente para pintar cobertura por país sin añadir dependencias al frontend.

    scripts/gen-world-map.py                     # descarga y regenera
    scripts/gen-world-map.py --src ne110.geojson # usa una copia local
    scripts/gen-world-map.py --epsilon 0.4       # más detalle (más peso)

SPDX-License-Identifier: MIT
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
import urllib.request

SRC_URL = (
    "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/"
    "geojson/ne_110m_admin_0_countries.geojson"
)
DEFAULT_OUT = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "frontend", "src", "components", "ui", "worldMapPaths.ts",
)

LAT_TOP, LAT_BOT = 84.0, -56.0
WIDTH, HEIGHT = 1000.0, 520.0
# Anillo menor que esto (en px²) es una isla que solo añade ruido.
MIN_RING_AREA = 6.0


def project(lon: float, lat: float) -> tuple[float, float]:
    lat = max(LAT_BOT, min(LAT_TOP, lat))
    x = (lon + 180.0) * WIDTH / 360.0
    y = (LAT_TOP - lat) * HEIGHT / (LAT_TOP - LAT_BOT)
    return x, y


def rdp(points: list[tuple[float, float]], eps: float) -> list[tuple[float, float]]:
    """Ramer-Douglas-Peucker iterativo (evita recursión profunda)."""
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        start, end = stack.pop()
        if end <= start + 1:
            continue
        x1, y1 = points[start]
        x2, y2 = points[end]
        dx, dy = x2 - x1, y2 - y1
        norm = math.hypot(dx, dy)
        best, idx = -1.0, -1
        for i in range(start + 1, end):
            px, py = points[i]
            if norm == 0:
                dist = math.hypot(px - x1, py - y1)
            else:
                dist = abs(dy * px - dx * py + x2 * y1 - y2 * x1) / norm
            if dist > best:
                best, idx = dist, i
        if best > eps and idx > 0:
            keep[idx] = True
            stack.append((start, idx))
            stack.append((idx, end))
    return [p for p, k in zip(points, keep) if k]


def ring_area(points: list[tuple[float, float]]) -> float:
    acc = 0.0
    for i, (x1, y1) in enumerate(points):
        x2, y2 = points[(i + 1) % len(points)]
        acc += x1 * y2 - x2 * y1
    return abs(acc) / 2.0


def ring_path(ring, eps: float, min_area: float) -> str:
    pts = rdp([project(lon, lat) for lon, lat in ring], eps)
    if len(pts) < 3:
        return ""
    if ring_area(pts) < min_area:
        return ""
    return "M" + "L".join("%.1f,%.1f" % p for p in pts) + "Z"


def country_paths(geometry, eps: float) -> str:
    if not geometry:
        return ""
    polygons = geometry["coordinates"]
    if geometry["type"] == "Polygon":
        polygons = [polygons]
    rings = []
    for polygon in polygons:
        for ring in polygon:
            d = ring_path(ring, eps, MIN_RING_AREA)
            if d:
                rings.append(d)
    if not rings:
        # País diminuto (Malta, Singapur…): conserva el anillo mayor sin filtro
        # de área para que siga siendo clicable.
        biggest, biggest_area = "", 0.0
        for polygon in polygons:
            for ring in polygon:
                pts = rdp([project(lon, lat) for lon, lat in ring], eps)
                if len(pts) < 3:
                    continue
                area = ring_area(pts)
                if area > biggest_area:
                    biggest_area = area
                    biggest = "M" + "L".join("%.1f,%.1f" % p for p in pts) + "Z"
        if biggest:
            rings.append(biggest)
    return "".join(rings)


def build(geojson: dict, eps: float) -> list[dict]:
    out = []
    for feature in geojson["features"]:
        props = feature["properties"]
        iso = (props.get("ISO_A2_EH") or "").strip()
        if not iso or iso == "-99":
            iso = (props.get("ISO_A2") or "").strip()
        if not iso or iso == "-99":
            continue
        d = country_paths(feature.get("geometry"), eps)
        if not d:
            continue
        out.append({
            "id": iso.lower(),
            "name": props.get("NAME_ES") or props.get("NAME") or iso,
            "en": props.get("NAME") or iso,
            "d": d,
        })
    out.sort(key=lambda c: c["id"])
    return out


def render(countries: list[dict]) -> str:
    lines = [
        "// More News — Agregador multilingüe de noticias RSS",
        "// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>",
        "// SPDX-License-Identifier: MIT",
        "//",
        "// GENERADO por scripts/gen-world-map.py — no editar a mano.",
        "// Fuente: Natural Earth 110m admin-0 countries (dominio público),",
        "// proyección equirectangular recortada a [-56°, 84°].",
        "",
        "export interface WorldCountryPath {",
        "  /** ISO 3166-1 alfa-2 en minúsculas (coincide con paises.iso2). */",
        "  id: string",
        "  /** Nombre en español. */",
        "  name: string",
        "  /** Nombre original (inglés). */",
        "  en: string",
        "  /** Trazado SVG en el sistema de coordenadas de WORLD_VIEWBOX. */",
        "  d: string",
        "}",
        "",
        "export const WORLD_VIEWBOX = '0 0 %d %d'" % (WIDTH, HEIGHT),
        "",
        "export const WORLD_PATHS: WorldCountryPath[] = [",
    ]
    for c in countries:
        lines.append(
            "  { id: %r, name: %r, en: %r, d: %r },"
            % (c["id"], c["name"], c["en"], c["d"])
        )
    lines.append("]")
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--src", help="GeoJSON local (si se omite, se descarga)")
    ap.add_argument("--out", default=DEFAULT_OUT)
    ap.add_argument("--epsilon", type=float, default=0.6,
                    help="tolerancia de simplificación en px (0.6 por defecto)")
    args = ap.parse_args()

    if args.src:
        with open(args.src, encoding="utf-8") as fh:
            data = json.load(fh)
    else:
        print("descargando %s" % SRC_URL, file=sys.stderr)
        req = urllib.request.Request(SRC_URL, headers={"User-Agent": "more-news-gen-map"})
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = json.load(resp)

    countries = build(data, args.epsilon)
    text = render(countries)
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write(text)
    print("%d países, %d KB -> %s"
          % (len(countries), len(text) // 1024, args.out))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
