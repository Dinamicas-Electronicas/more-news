# Opciones de optimización del traductor

Documento de análisis. **No cambia la configuración actual**: el traductor se
queda con 3 workers, `MAX_SEQ_PER_CALL=8`, `int8` y 2 hilos por worker.

## Estado medido

Equipo de referencia:

- Intel i5-8265U: 4 núcleos / 8 hilos
- 23 GB de RAM
- Sin GPU NVIDIA
- Modelo: NLLB-200 distilled 600M, CTranslate2 `int8`, CPU

Pruebas realizadas con noticias reales:

| Configuración | Ritmo aproximado |
|---|---:|
| 2 traductores | ~34 noticias/min |
| 3 traductores | ~43–75 noticias/min según tamaño de los artículos |
| 4 traductores | ~60 noticias/min |
| 3 traductores + `MAX_SEQ_PER_CALL=16` | peor que 8 |

Conclusión: **3 traductores es el mejor equilibrio en esta CPU**. El cuarto
worker añade contención y `MAX_SEQ_PER_CALL=16` empeora porque los lotes reales
son pequeños y CTranslate2 rellena secuencias vacías.

La cola pendiente crece porque el scheduler encola mucho más de lo que esta CPU
puede traducir. El límite no es el batch: es CPU + contenido completo.

## Opciones, de mayor a menor impacto

### 1. Fast lane: título + resumen primero, contenido después

Ahora se traduce título, resumen y contenido completo (hasta 80.000 caracteres).
El contenido domina el tiempo.

Propuesta:

- Traducir primero título + resumen y marcar la noticia como disponible.
- Traducir el contenido en una segunda pasada, o solo cuando se abre la noticia
  / se usa en el Noticiario.

Impacto esperado: **5–10× más noticias traducidas por minuto** en la métrica
principal, sin cambiar de modelo.

### 2. Limitar el contenido traducido

Bajar `MAX_BODY_CHARS` de 80.000 a 10.000–15.000 acelera mucho sin tocar el
modelo. Se sacrifica la traducción de artículos muy largos.

### 3. Escalado horizontal con traductores remotos

La aplicación ya soporta workers remotos por WebSocket. Es la vía correcta para
esta escala: otra máquina suma capacidad real sin competir por la CPU local.

### 4. GPU NVIDIA

CTranslate2 en CUDA suele ser **10–20× más rápido** que CPU para NLLB. Es la
mayor mejora posible, pero requiere hardware compatible.

### 5. Modelo alternativo

- NLLB-200 distilled 600M ya es la variante pequeña.
- OPUS-MT/Marian por par de idiomas: mucho más rápido en CPU, calidad inferior
  y un modelo por idioma.
- Caché Redis de traducciones repetidas: útil si muchos medios republican el
  mismo texto, pero no resuelve el volumen general.

### 6. Ajustes menores

- `MAX_NEW_TOKENS` más bajo (512–1024) reduce el KV cache; no acelera el CPU,
  pero permite más concurrencia.
- `CT2_INTRA_THREADS`: 2 por worker es el valor probado; 1 podría reducir
  contención con 4 workers, pero no se ha medido.
- `TRANSLATOR_BATCH` controla la frecuencia de reporte, no la velocidad real.
- Caché de chunks por Redis: solo si se instala Redis.

## Recomendación

Mantener la configuración actual:

```text
translator_workers=3
MAX_SEQ_PER_CALL=8
CT2_COMPUTE_TYPE=int8
CT2_INTRA_THREADS=2
```

Si se quiere mejorar de verdad la velocidad:

1. Implementar el modo `fast` (título + resumen primero).
2. Añadir un traductor remoto en otra máquina.
3. O instalar una GPU NVIDIA.
