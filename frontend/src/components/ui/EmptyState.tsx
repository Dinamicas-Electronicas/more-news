// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { Search, Rss, Globe, AlertTriangle, Inbox } from 'lucide-react'
import { useI18n } from '../../i18n/I18nContext'

interface EmptyStateProps {
  icon?: 'search' | 'rss' | 'globe' | 'alert' | 'inbox'
  title: string
  description: string
  action?: {
    label: string
    onClick: () => void
  }
  className?: string
}

export function EmptyState({
  icon = 'search',
  title,
  description,
  action,
  className = ''
}: EmptyStateProps) {
  const icons = {
    search: Search,
    rss: Rss,
    globe: Globe,
    alert: AlertTriangle,
    inbox: Inbox,
  }

  const Icon = icons[icon]

  return (
    <div className={`flex flex-col items-center justify-center py-16 px-4 text-center ${className}`}>
      <div className="w-16 h-16 bg-gray-100 rounded-full flex items-center justify-center mb-4">
        <Icon className="w-8 h-8 text-gray-400" />
      </div>
      <h3 className="text-lg font-medium text-rss-text-primary mb-2">{title}</h3>
      <p className="text-rss-text-secondary max-w-md mb-6">{description}</p>
      {action && (
        <button
          onClick={action.onClick}
          className="btn-primary"
        >
          {action.label}
        </button>
      )}
    </div>
  )
}

export function NoResultsFound({
  query,
  onClearFilters
}: {
  query?: string
  onClearFilters?: () => void
}) {
  const { t } = useI18n()
  return (
    <EmptyState
      icon="search"
      title={t('No se encontraron resultados')}
      description={query
        ? t('No hay noticias que coincidan con «{{query}}». Intenta con otros términos de búsqueda.', { query })
        : t('No hay noticias que coincidan con los filtros seleccionados.')}
      action={onClearFilters ? {
        label: t('Limpiar filtros'),
        onClick: onClearFilters
      } : undefined}
    />
  )
}

export function NoNewsYet({
  onAddFeed
}: {
  onAddFeed?: () => void
}) {
  const { t } = useI18n()
  return (
    <EmptyState
      icon="rss"
      title={t('No hay noticias todavía')}
      description={t('Aún no se han agregado fuentes RSS. Agrega tu primera fuente para empezar a ver noticias.')}
      action={onAddFeed ? {
        label: t('Agregar fuente RSS'),
        onClick: onAddFeed
      } : undefined}
    />
  )
}

export function NoFeedsConfigured({
  onAddFeed
}: {
  onAddFeed?: () => void
}) {
  const { t } = useI18n()
  return (
    <EmptyState
      icon="rss"
      title={t('No hay fuentes configuradas')}
      description={t('No se han agregado fuentes RSS. Agrega tu primera fuente para empezar a recibir noticias.')}
      action={onAddFeed ? {
        label: t('Agregar fuente RSS'),
        onClick: onAddFeed
      } : undefined}
    />
  )
}

export function NoSearchResults({
  query,
  onSearch
}: {
  query?: string
  onSearch?: () => void
}) {
  const { t } = useI18n()
  return (
    <EmptyState
      icon="search"
      title={t('Sin resultados')}
      description={query
        ? t('No se encontraron resultados para «{{query}}». Prueba con términos más generales.', { query })
        : t('Ingresa un término de búsqueda para encontrar noticias.')}
      action={onSearch ? {
        label: t('Nueva búsqueda'),
        onClick: onSearch
      } : undefined}
    />
  )
}

export function OfflineState({
  onRetry
}: {
  onRetry?: () => void
}) {
  const { t } = useI18n()
  return (
    <EmptyState
      icon="alert"
      title={t('Sin conexión')}
      description={t('No se puede conectar al servidor. Verifica tu conexión a internet e intenta de nuevo.')}
      action={onRetry ? {
        label: t('Reintentar'),
        onClick: onRetry
      } : undefined}
    />
  )
}

export function ErrorState({
  message = 'Ha ocurrido un error inesperado',
  onRetry
}: {
  message?: string
  onRetry?: () => void
}) {
  const { t } = useI18n()
  return (
    <EmptyState
      icon="alert"
      title={t('Error')}
      description={t(message)}
      action={onRetry ? {
        label: t('Reintentar'),
        onClick: onRetry
      } : undefined}
    />
  )
}