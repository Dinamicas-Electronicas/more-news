// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { Globe } from 'lucide-react'
import { useI18n, type Language } from '../../i18n/I18nContext'

interface LanguageSwitcherProps {
  compact?: boolean
  className?: string
}

const OPTIONS: Array<{ value: Language; label: string; flag: string }> = [
  { value: 'es', label: 'Español', flag: '🇪🇸' },
  { value: 'en', label: 'English', flag: '🇬🇧' },
]

/**
 * Selector de idioma de la interfaz (español / inglés).
 * Se guarda en localStorage, así que la preferencia sobrevive a la recarga.
 */
export function LanguageSwitcher({ compact = false, className = '' }: LanguageSwitcherProps) {
  const { lang, setLang, t } = useI18n()

  if (compact) {
    return (
      <div
        className={`inline-flex items-center rounded-lg border border-rss-border bg-rss-bg-secondary p-0.5 ${className}`}
        role="group"
        aria-label={t('Idioma')}
      >
        {OPTIONS.map((option) => (
          <button
            key={option.value}
            type="button"
            onClick={() => setLang(option.value)}
            aria-pressed={lang === option.value}
            title={t(option.label)}
            className={`px-2 py-1 rounded-md text-xs font-mono transition-colors ${
              lang === option.value
                ? 'bg-rss-green-dim text-rss-green-phosphor'
                : 'text-rss-text-secondary hover:text-rss-text-primary'
            }`}
          >
            {option.value.toUpperCase()}
          </button>
        ))}
      </div>
    )
  }

  return (
    <label className={`flex items-center gap-2 ${className}`}>
      <Globe className="h-4 w-4 text-rss-text-secondary" aria-hidden="true" />
      <span className="sr-only">{t('Idioma')}</span>
      <select
        value={lang}
        onChange={(event) => setLang(event.target.value as Language)}
        className="input py-1.5 text-sm w-auto"
      >
        {OPTIONS.map((option) => (
          <option key={option.value} value={option.value}>
            {option.flag} {option.label}
          </option>
        ))}
      </select>
    </label>
  )
}

export default LanguageSwitcher
