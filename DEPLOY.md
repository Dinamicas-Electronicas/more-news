# More News — Despliegue nativo

More News funciona como procesos independientes. No necesita orquestadores ni
servicios externos obligatorios.

- **Linux**: paquete `.deb` con PostgreSQL del sistema y unidades systemd.
  Guía: [`docs/LINUX.md`](docs/LINUX.md) y [`rss/README.md`](rss/README.md).
- **Windows**: instalador MSI con PostgreSQL portable y servicios WinSW.
  Guía: [`docs/WINDOWS.md`](docs/WINDOWS.md).

## Linux (Ubuntu 24.04+)

```bash
sudo apt install ./more-news_<version>_amd64.deb
more-newsctl status
more-newsctl url
```

Servicios principales:

```bash
sudo systemctl status 'more-news-*'
sudo more-newsctl restart
sudo journalctl -u more-news-server -f
```

El instalador crea `/etc/more-news/more-news.env`, aplica `database/schema.sql`, siembra
`feeds.csv` y arranca todo. El API y la SPA escuchan solo en
`http://127.0.0.1:8080` (o el primer puerto libre 8081-8099).

### Base de datos

```bash
sudo more-newsctl db apply
sudo more-newsctl db backup
sudo more-newsctl db restore /ruta/copia.dump
sudo more-newsctl db reset --yes   # BORRA noticias y usuarios
```

### Feeds

```bash
./scripts/seed-feeds.sh
```

La conexión se toma de `DATABASE_URL` o de `DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASS`.
El script es idempotente y no necesita contenedores.

### Caché

Por defecto la caché es en memoria (`REDIS_URL=""`). Si se quiere Redis, se
define `REDIS_URL` y se purga con:

```bash
redis-cli -u "$REDIS_URL" DEL stats stats:v2
redis-cli -u "$REDIS_URL" --scan --pattern 'feedlist:*' | xargs -r redis-cli -u "$REDIS_URL" DEL
```

## Windows

```powershell
.\windows\build.ps1 -CoreOnly
# o instalar el MSI de dist\windows
```

Servicios: `MoreNewsServer`, `MoreNewsIngestor`, `MoreNewsScraper`, etc. Se gestionan desde
`services.msc` o desde el panel **Admin → System**.

## Remote workers

Son procesos Python independientes que se conectan por WebSocket. Ver
[`remote-worker/README.md`](remote-worker/README.md).

```bash
cd remote-worker
cp .env.example .env
./start.sh
```

## Comprobaciones

```bash
# Go
make test

# Frontend
cd frontend && npm test && npm run build

# Esquema
make check-schema

# Paquete Linux
./rss/tests/smoke-test.sh
```

## Problemas frecuentes

| Síntoma | Qué revisar |
|---|---|
| API no responde | `systemctl status more-news-server`, `journalctl -u more-news-server` |
| 404 en la SPA | compilar con `-tags webui` y que `frontend/dist` exista |
| Sin noticias | `systemctl status more-news-ingestor`, `psql` y `feeds` |
| `total: 0` en feeds | ejecutar `./scripts/seed-feeds.sh` |
| Traducciones paradas | `more-newsctl ai install` y `more-newsctl workers status` |
