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
| `more-news-postgres` | PostgreSQL | 55432 (loopback) | Fuente de verdad |
| caché | memoria (o Redis opcional) | — | Respuestas rápidas |

### API y frontend
| Servicio | Binario | Puerto | Propósito |
|---|---|---|---|
| `more-news-server` | `server` | 8080 (loopback) | API REST + SPA embebida |

### Ingesta
| Servicio | Binario | Frecuencia | Propósito |
|---|---|---|---|
| `more-news-ingestor` | `rss-ingestor` | configurable | RSS → noticias |

### Procesamiento de texto
| Servicio | Proceso | Input | Output |
|---|---|---|---|
| `more-news-langdetect` | Python | noticias.lang=NULL | noticias.lang |
| `more-news-translator`, `more-news-translator@N` | Python | traducciones.pending | traducciones.done |
| `more-news-ner` | Python/spaCy | traducciones.done | tags |

### Enriquecimiento
| Servicio | Proceso | Input | Output |
|---|---|---|---|
| `more-news-embeddings` | Python | traducciones.done | traduccion_embeddings |
| `more-news-wiki` | Go | tags | wiki_summary |
| `more-news-topics` | Go | noticias | news_topics |
| `more-news-scraper` | Go | noticias.resumen | noticias.contenido |
| `more-news-event-clustering` | Go | noticias | event_clusters |

`related` y `cooccurrences` son trabajos SQL del servidor.

### Workers opcionales
| Servicio | Hardware |
|---|---|
| `more-news-translator` con drop-in NVIDIA | GPU NVIDIA |

## Variables compartidas

```yaml
SERVER_HOST: 127.0.0.1
SERVER_PORT: 8080
DATABASE_URL: postgres://morenews:...@127.0.0.1:55432/morenews?sslmode=disable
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
