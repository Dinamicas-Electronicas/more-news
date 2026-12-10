// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { Component, type ReactNode } from 'react'
import { useI18n } from '../i18n/I18nContext'

interface Props {
  children: ReactNode
}

interface State {
  hasError: boolean
  message: string
}

/** Pantalla de error traducida (los hooks no están disponibles en una clase). */
function ErrorFallback({ message }: { message: string }) {
  const { t } = useI18n()

  return (
    <div className="min-h-screen flex items-center justify-center p-6">
      <div className="max-w-md text-center">
        <h1 className="text-xl font-bold mb-2">{t('Algo salió mal')}</h1>
        <p className="text-rss-text-secondary mb-4">
          {t('La vista no pudo renderizarse. Recarga o vuelve al inicio.')}
        </p>
        {message && (
          <pre className="text-xs bg-gray-100 dark:bg-gray-800 p-2 rounded mb-4 overflow-auto">{message}</pre>
        )}
        <div className="flex gap-2 justify-center">
          <button onClick={() => window.location.reload()} className="btn-primary">
            {t('Recargar')}
          </button>
          <a href="/" className="btn-secondary">
            {t('Volver al inicio')}
          </a>
        </div>
      </div>
    </div>
  )
}

export class ErrorBoundary extends Component<Props, State> {
  state: State = { hasError: false, message: '' }

  static getDerivedStateFromError(err: unknown): State {
    return { hasError: true, message: err instanceof Error ? err.message : String(err) }
  }

  componentDidCatch(err: unknown) {
    console.error('ErrorBoundary caught:', err)
  }

  render() {
    if (this.state.hasError) {
      return <ErrorFallback message={this.state.message} />
    }
    return this.props.children
  }
}
