// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

/**
 * i18n ligero, sin dependencias externas.
 *
 * El español es el idioma fuente: en el código se escribe el texto en español
 * y se envuelve con `t()`. El catálogo `en` traduce esas cadenas al inglés.
 * Si falta una traducción se devuelve el texto original, de modo que la
 * interfaz nunca se queda en blanco.
 *
 * Uso:
 *   const { t, lang, setLang, dateLocale, locale } = useI18n()
 *   <h1>{t('Resumen de inteligencia')}</h1>
 *   <p>{t('{{count}} países con noticias', { count: 185 })}</p>
 */

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from 'react'
import { enUS, es as esLocale } from 'date-fns/locale'
import type { Locale } from 'date-fns'
import catalog from './messages'

export type Language = 'es' | 'en'

const STORAGE_KEY = 'morenews_lang'

function detectInitialLanguage(): Language {
  if (typeof window === 'undefined') return 'es'
  const stored = window.localStorage.getItem(STORAGE_KEY)
  if (stored === 'es' || stored === 'en') return stored
  const browser = (navigator.language || 'es').toLowerCase()
  return browser.startsWith('en') ? 'en' : 'es'
}

function interpolate(template: string, vars?: Record<string, string | number>): string {
  if (!vars) return template
  return template.replace(/\{\{\s*(\w+)\s*\}\}/g, (match, key) => {
    const value = vars[key]
    return value === undefined || value === null ? match : String(value)
  })
}

/**
 * Traducción fuera de componentes React (hooks con alert(), helpers, etc.).
 * Lee el idioma actual de localStorage / <html lang>.
 */
export function translate(text: string, vars?: Record<string, string | number>): string {
  if (typeof window === 'undefined') return interpolate(text, vars)
  const stored = window.localStorage.getItem(STORAGE_KEY)
  const lang: Language =
    stored === 'en' ? 'en' : stored === 'es' ? 'es' : document.documentElement.lang === 'en' ? 'en' : 'es'
  if (lang === 'es') return interpolate(text, vars)
  return interpolate(catalog[text] ?? text, vars)
}

interface I18nContextValue {
  lang: Language
  locale: string
  dateLocale: Locale
  setLang: (lang: Language) => void
  toggleLang: () => void
  t: (text: string, vars?: Record<string, string | number>) => string
  /** Formatea un número con la configuración regional activa. */
  formatNumber: (value: number) => string
  /** Formatea fecha/hora con la configuración regional activa. */
  formatDate: (
    value: Date | string | number,
    options?: Intl.DateTimeFormatOptions,
  ) => string
}

const I18nContext = createContext<I18nContextValue | null>(null)

export function I18nProvider({ children }: { children: ReactNode }) {
  const [lang, setLangState] = useState<Language>(detectInitialLanguage)

  useEffect(() => {
    document.documentElement.lang = lang
    document.title =
      lang === 'en'
        ? 'More News - World News · Dinámicas Electrónicas'
        : 'More News - Noticias del Mundo · Dinámicas Electrónicas'
    window.localStorage.setItem(STORAGE_KEY, lang)
  }, [lang])

  const setLang = useCallback((next: Language) => {
    setLangState(next)
  }, [])

  const toggleLang = useCallback(() => {
    setLangState((current) => (current === 'es' ? 'en' : 'es'))
  }, [])

  const t = useCallback(
    (text: string, vars?: Record<string, string | number>) => {
      if (lang === 'es') return interpolate(text, vars)
      return interpolate(catalog[text] ?? text, vars)
    },
    [lang],
  )

  const locale = lang === 'es' ? 'es-ES' : 'en-US'
  const dateLocale = lang === 'es' ? esLocale : enUS

  const formatNumber = useCallback(
    (value: number) => new Intl.NumberFormat(locale).format(value),
    [locale],
  )

  const formatDate = useCallback(
    (value: Date | string | number, options?: Intl.DateTimeFormatOptions) => {
      const date = value instanceof Date ? value : new Date(value)
      if (Number.isNaN(date.getTime())) return ''
      return new Intl.DateTimeFormat(locale, options).format(date)
    },
    [locale],
  )

  const value = useMemo<I18nContextValue>(
    () => ({
      lang,
      locale,
      dateLocale,
      setLang,
      toggleLang,
      t,
      formatNumber,
      formatDate,
    }),
    [lang, locale, dateLocale, setLang, toggleLang, t, formatNumber, formatDate],
  )

  return <I18nContext.Provider value={value}>{children}</I18nContext.Provider>
}

export function useI18n(): I18nContextValue {
  const context = useContext(I18nContext)
  if (!context) {
    throw new Error('useI18n must be used within I18nProvider')
  }
  return context
}

/** Atajo para componentes que solo necesitan traducir. */
export function useT() {
  return useI18n().t
}

export default I18nContext
