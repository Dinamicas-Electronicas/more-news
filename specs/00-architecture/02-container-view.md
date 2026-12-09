# Architecture 02 — Vista de procesos

## Topología nativa

```
                    127.0.0.1:8080
                          │
                    ┌─────┴─────┐
                    │  server   │  API Go + SPA embebida
                    └─────┬─────┘
                          │
          ┌───────────────┼────────────────┐
          │               │                │
    ┌─────┴─────┐   ┌─────┴─────┐   ┌─────┴─────┐
    │ postgres  │   │  ingestor │   │ workers   │
    │  :55432   │   │   (Go)    │   │ Go/Python │
    └───────────┘   └───────────┘   └─────┬─────┘
                                          │
          ┌───────────────────────────────┼───────────────────────────────┐
          │               │               │               │               │
    ┌─────┴─────┐   ┌─────┴─────┐   ┌─────┴─────┐   ┌─────┴─────┐   ┌─────┴─────┐
    │ scraper   │   │ discovery │   │  topics   │   │    wiki   │   │ clustering│
    └───────────┘   └───────────┘   └───────────┘   └───────────┘   └───────────┘

    ┌───────────┐   ┌───────────┐   ┌───────────┐   ┌───────────┐
    │langdetect │   │    ner    │   │embeddings │   │translator │
    │ (Python)  │   │  (spaCy)  │   │ (MiniLM)  │   │  NLLB xN  │
    └───────────┘   └───────────┘   └───────────┘   └───────────┘
```

## Servicios por función

### Núcleo de datos
| Servicio | Proceso | Puerto | Propósito |
|---|---|---|---|
| `rss2-postgres` | PostgreSQL | 55432 (loopback) | Fuente de verdad |
| caché | memoria (o Redis opcional) | — | Respuestas rápidas |

### API y frontend
| Servicio | Binario | Puerto | Propósito |
|---|---|---|---|
| `rss2-server` | `server` | 8080 (loopback) | API REST + SPA embebida |

### Ingesta
| Servicio | Binario | Frecuencia | Propósito |
|---|---|---|---|
| `rss2-ingestor` | `rss-ingestor` | configurable | RSS → noticias |

### Procesamiento de texto
| Servicio | Proceso | Input | Output |
|---|---|---|---|
| `rss2-langdetect` | Python | noticias.lang=NULL | noticias.lang |
| `rss2-translator`, `rss2-translator@N` | Python | traducciones.pending | traducciones.done |
| `rss2-ner` | Python/spaCy | traducciones.done | tags |

### Enriquecimiento
| Servicio | Proceso | Input | Output |
|---|---|---|---|
| `rss2-embeddings` | Python | traducciones.done | traduccion_embeddings |
| `rss2-wiki` | Go | tags | wiki_summary |
| `rss2-topics` | Go | noticias | news_topics |
| `rss2-scraper` | Go | noticias.resumen | noticias.contenido |
| `rss2-event-clustering` | Go | noticias | event_clusters |

`related` y `cooccurrences` son trabajos SQL del servidor.

### Workers opcionales
| Servicio | Hardware |
|---|---|
| `rss2-translator` con drop-in NVIDIA | GPU NVIDIA |

## Variables compartidas

```yaml
SERVER_HOST: 127.0.0.1
SERVER_PORT: 8080
DATABASE_URL: postgres://rss:...@127.0.0.1:55432/rss?sslmode=disable
REDIS_URL: ""   # vacío = caché en memoria
```

## Aislamiento

- Todos los puertos escuchan en loopback.
- Cada worker Go tiene su `WORKER_HEALTH_PORT` (18081-18085).
- Los servicios se registran como unidades systemd (Linux) o WinSW (Windows).

## Healthchecks

- API: `GET /health`.
- Workers Go: `GET /health` en su `WORKER_HEALTH_PORT`.
- PostgreSQL: `pg_isready`.

---

© 2026 Dinámicas Electrónicas · <dinamicas.electronicas@gmail.com> · Licencia MIT
