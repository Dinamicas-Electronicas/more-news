// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { ExternalLink, Trash2 } from 'lucide-react'
import { apiService, type News } from '../../services/api'
import { useI18n } from '../../i18n/I18nContext'

interface SourceBadgeProps {
  news: News
  /** Oculta el nombre y deja solo icono + acciones (para listas compactas). */
  compact?: boolean
  className?: string
  /** Se llama cuando la fuente se ha eliminado correctamente. */
  onDeleted?: () => void
}

function hostOf(url?: string): string {
  if (!url) return ''
  try {
    return new URL(url).hostname.replace(/^www\./, '')
  } catch {
    return ''
  }
}

function faviconFor(url?: string): string {
  const host = hostOf(url)
  if (!host) return ''
  // Servicio público de favicons; si falla, la imagen se oculta sin romper la fila.
  return `https://www.google.com/s2/favicons?domain=${encodeURIComponent(host)}&sz=64`
}

/**
 * Muestra la fuente de una noticia con su icono, un enlace a la fuente y la
 * acción de eliminar la fuente (y sus noticias) desde la propia noticia.
 */
export function SourceBadge({ news, compact = false, className = '', onDeleted }: SourceBadgeProps) {
  const { t } = useI18n()
  const queryClient = useQueryClient()
  const [iconFailed, setIconFailed] = useState(false)
  const [deleting, setDeleting] = useState(false)

  const sourceName = news.fuente_nombre?.trim()
  if (!sourceName) return null

  const sourceURL = news.feed_url || ''
  const icon = faviconFor(sourceURL || news.url)
  // Borrar una fuente exige sesión (el backend protege DELETE /feeds/:id).
  const canDelete = Boolean(news.feed_id && news.feed_id > 0 && localStorage.getItem('token'))

  const openSource = (event: React.MouseEvent) => {
    event.preventDefault()
    event.stopPropagation()
    if (sourceURL) {
      window.open(sourceURL, '_blank', 'noopener,noreferrer')
    }
  }

  const deleteSource = async (event: React.MouseEvent) => {
    event.preventDefault()
    event.stopPropagation()
    const feedId = news.feed_id
    if (!feedId) return
    const confirmed = window.confirm(
      t('¿Eliminar la fuente «{{name}}» y todas sus noticias?', { name: sourceName }),
    )
    if (!confirmed) return

    setDeleting(true)
    try {
      await apiService.deleteFeed(feedId)
      // El borrado en cascada afecta a noticias, feeds, stats y listas.
      await queryClient.invalidateQueries()
      window.dispatchEvent(new Event('morenews:source-deleted'))
      onDeleted?.()
    } catch {
      window.alert(t('No se pudo eliminar la fuente'))
    } finally {
      setDeleting(false)
    }
  }

  return (
    <span className={`inline-flex items-center gap-1.5 min-w-0 ${className}`}>
      {icon && !iconFailed ? (
        <img
          src={icon}
          alt=""
          className="h-4 w-4 rounded-sm object-contain shrink-0 bg-rss-bg-secondary"
          loading="lazy"
          onError={() => setIconFailed(true)}
        />
      ) : (
        <span className="h-4 w-4 rounded-sm bg-rss-bg-secondary shrink-0" aria-hidden="true" />
      )}

      {sourceURL ? (
        <button
          type="button"
          onClick={openSource}
          title={t('Ir a la fuente')}
          className="inline-flex items-center gap-1 min-w-0 text-inherit hover:text-rss-green-phosphor transition-colors"
        >
          {!compact && <span className="truncate max-w-[150px] font-medium">{sourceName}</span>}
          <ExternalLink className="h-3 w-3 shrink-0 opacity-70" aria-hidden="true" />
        </button>
      ) : (
        !compact && <span className="truncate max-w-[150px] font-medium">{sourceName}</span>
      )}

      {canDelete && (
        <button
          type="button"
          onClick={deleteSource}
          disabled={deleting}
          title={t('Eliminar fuente')}
          aria-label={t('Eliminar fuente')}
          className="inline-flex items-center justify-center h-5 w-5 rounded text-rss-text-secondary hover:text-rss-red hover:bg-red-50 transition-colors disabled:opacity-40"
        >
          <Trash2 className="h-3 w-3" />
        </button>
      )}
    </span>
  )
}

export default SourceBadge
