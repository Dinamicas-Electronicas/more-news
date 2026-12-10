// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useQuery } from '@tanstack/react-query'
import { apiService, Stats } from '../services/api'
import { Link, useNavigate } from 'react-router-dom'
import { 
  Globe, TrendingUp, Activity, Newspaper, 
  MapPin, Radio, Languages
} from 'lucide-react'
import { useState, useMemo } from 'react'
import { WorldMap } from '../components/ui/WorldMap'
import { useI18n } from '../i18n/I18nContext'

// Simple SVG-based bar chart component
function MiniBarChart({ data, color }: { data: Array<{ hour: string; total: number }>; color: string }) {
  const { t } = useI18n()
  if (!data || data.length === 0) return <div className="h-full flex items-center justify-center text-rss-text-secondary text-xs">{t('Sin datos')}</div>
  
  const max = Math.max(...data.map(d => d.total), 1)
  // Con pocos puntos una barra flex-1 ocupa todo el ancho y parece un bloque;
  // se limita el ancho para que siga leyéndose como un gráfico de barras.
  const maxWidth = data.length < 24 ? 36 : undefined

  return (
    <div className="flex items-end gap-1 h-full">
      {data.map((d, i) => {
        const height = (d.total / max) * 100
        return (
          <div 
            key={i} 
            className="rounded-t transition-all hover:opacity-80"
            style={{ 
              flex: maxWidth ? '0 0 auto' : '1 1 0%',
              width: maxWidth,
              height: `${Math.max(height, 4)}%`,
              backgroundColor: color,
              opacity: 0.7 + (i / data.length) * 0.3
            }}
            title={`${d.hour}: ${d.total}`}
          />
        )
      })}
    </div>
  )
}

// Language bar component
function LanguageBar({ lang, count, max, flag }: { lang: string; count: number; max: number; flag: string }) {
  const { formatNumber } = useI18n()
  const width = (count / max) * 100
  return (
    <div className="flex items-center gap-2">
      <span className="text-lg w-7 shrink-0 leading-none">{flag}</span>
      <span className="w-12 text-xs font-mono text-rss-text-secondary">{lang.toUpperCase()}</span>
      <div className="flex-1 h-2 bg-rss-bg-secondary border border-rss-border rounded-full overflow-hidden">
        <div 
          className="h-full rounded-full transition-all duration-500"
          style={{ width: `${width}%`, backgroundColor: '#47B881' }}
        />
      </div>
      <span className="w-16 text-right text-xs font-mono text-rss-text-secondary">{formatNumber(count)}</span>
    </div>
  )
}

// Category bar component  
function CategoryBar({ name, count, max, color }: { name: string; count: number; max: number; color: string }) {
  const { formatNumber } = useI18n()
  const width = (count / max) * 100
  return (
    <div className="flex items-center gap-2">
      <span className="w-4 h-4 rounded" style={{ backgroundColor: color }} />
      <span className="flex-1 text-sm text-rss-text-primary truncate">{name}</span>
      <div className="w-24 h-2 bg-rss-bg-secondary border border-rss-border rounded-full overflow-hidden">
        <div 
          className="h-full rounded-full transition-all duration-500"
          style={{ width: `${width}%`, backgroundColor: color }}
        />
      </div>
      <span className="w-16 text-right text-xs font-mono text-rss-text-secondary">{formatNumber(count)}</span>
    </div>
  )
}

const CATEGORY_COLORS = [
  '#72FF8A', '#78B9FF', '#FFC66D', '#FF5F64', '#B794F4',
  '#89B4FA', '#F5A623', '#F472B6', '#34D399', '#FBBF24'
]

export function GlobalMonitor() {
  const { t, locale, formatNumber } = useI18n()
  const { data: stats } = useQuery<Stats>({
    queryKey: ['stats'],
    queryFn: () => apiService.getStats(),
    refetchInterval: 30000,
  })

  // Fallback cuando /stats devuelve 0 fuentes (caché antigua o arranque frío).
  const missingActiveFeeds = !(stats?.active_feeds || stats?.total_feeds)
  const { data: activeFeedsFallback } = useQuery({
    queryKey: ['active-feeds-count'],
    queryFn: () => apiService.getFeeds({ activo: 'true', per_page: 1 }),
    enabled: missingActiveFeeds,
    refetchInterval: 60000,
  })
  const activeFeeds = stats?.active_feeds || stats?.total_feeds || activeFeedsFallback?.total || 0

  const [timeRange, setTimeRange] = useState<'12h' | '24h' | '2d' | '3d'>('24h')
  const [selectedCountry, setSelectedCountry] = useState<number | undefined>()
  const navigate = useNavigate()

  const handleCountryClick = (countryId: number) => {
    setSelectedCountry(countryId)
    navigate(`/search?country_id=${countryId}`)
  }

  // Get translation activity data based on time range
  const activityData = useMemo(() => {
    switch (timeRange) {
      case '12h': return stats?.translation_stats_12h || []
      case '24h': return stats?.translation_stats_24h || []
      case '2d': return stats?.translation_stats_2d || []
      case '3d': return stats?.translation_stats_3d || []
      default: return stats?.translation_stats_24h || []
    }
  }, [stats, timeRange])

  // Max values for bars
  const maxLangCount = useMemo(() => 
    Math.max(...(stats?.top_languages?.map(l => l.count) || [1]), 1),
  [stats])

  const maxCatCount = useMemo(() => 
    Math.max(...(stats?.top_categories?.map(c => c.count) || [1]), 1),
  [stats])

  // Cobertura completa para el mapa; si el API es antiguo, cae al top 10.
  const mapCountries = useMemo(
    () => stats?.map_countries ?? stats?.top_countries ?? [],
    [stats],
  )

  const maxCountryCount = useMemo(() =>
    Math.max(...(mapCountries.map(c => c.count) || [1]), 1),
  [mapCountries])

  // Calculate totals
  const totalActivity = useMemo(() => 
    activityData.reduce((sum, d) => sum + d.total, 0),
  [activityData])

  const totalItems = useMemo(() => 
    activityData.reduce((sum, d) => sum + d.items, 0),
  [activityData])

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-rss-text-primary flex items-center gap-3">
            <Globe className="h-6 w-6 text-rss-green-phosphor" />
            {t('Inteligencia global')}
          </h1>
          <p className="text-sm text-rss-text-secondary mt-1">
            {t('Monitorización en tiempo real de la agregación y traducción de noticias')}
          </p>
        </div>
        <div className="flex items-center gap-2 text-xs font-mono">
          <span className="w-2 h-2 rounded-full bg-rss-green-phosphor animate-pulse" />
          <span className="text-rss-text-secondary">{t('En vivo')}</span>
        </div>
      </div>

      {/* Top Metrics Row */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="panel relative overflow-hidden">
          <div className="absolute inset-0 opacity-10">
            <MiniBarChart data={activityData.slice(-12)} color="#47B881" />
          </div>
          <div className="relative">
            <div className="flex items-center gap-2 mb-2">
              <Newspaper className="h-4 w-4 text-rss-green-phosphor" />
              <span className="text-xs font-mono uppercase text-rss-text-secondary">{t('Noticias totales')}</span>
            </div>
            <div className="text-3xl font-bold text-rss-text-primary font-mono">
              {stats?.total_news?.toLocaleString(locale) || '—'}
            </div>
            <div className="flex items-center gap-3 mt-2 text-xs">
              <span className="text-rss-text-secondary">{t('Hoy')}: <span className="text-rss-green-phosphor font-mono">{formatNumber(stats?.news_today || 0)}</span></span>
              <span className="text-rss-text-secondary">|</span>
              <span className="text-rss-text-secondary">{t('Esta semana')}: <span className="text-rss-text-primary font-mono">{formatNumber(stats?.news_this_week || 0)}</span></span>
            </div>
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 mb-2">
            <Radio className="h-4 w-4 text-rss-blue" />
            <span className="text-xs font-mono uppercase text-rss-text-secondary">{t('Fuentes activas')}</span>
          </div>
          <div className="text-3xl font-bold text-rss-text-primary font-mono">
            {formatNumber(activeFeeds)}
          </div>
          <div className="flex items-center gap-2 mt-2 text-xs">
            <span className="text-rss-text-secondary">{t('Fuentes monitorizadas')}</span>
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 mb-2">
            <span className="text-base leading-none" aria-hidden="true">🇪🇸</span>
            <span className="text-xs font-mono uppercase text-rss-text-secondary">{t('Traducidas')}</span>
          </div>
          <div className="text-3xl font-bold text-rss-text-primary font-mono">
            {stats?.total_translated?.toLocaleString(locale) || '—'}
          </div>
          <div className="flex items-center gap-3 mt-2 text-xs">
            <span className="text-rss-text-secondary">{t('Pendientes:')} <span className="text-rss-amber font-mono">{formatNumber(stats?.translations_pending || 0)}</span></span>
            <span className="text-rss-text-secondary">{t('Errores:')} <span className="text-rss-red font-mono">{formatNumber(stats?.translations_error || 0)}</span></span>
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 mb-2">
            <Activity className="h-4 w-4 text-rss-amber" />
            <span className="text-xs font-mono uppercase text-rss-text-secondary">{t('Noticias este mes')}</span>
          </div>
          <div className="text-3xl font-bold text-rss-text-primary font-mono">
            {stats?.news_this_month?.toLocaleString(locale) || '—'}
          </div>
        </div>
      </div>

      {/* Translation Activity Chart */}
      <div className="panel">
        <div className="flex items-center justify-between mb-4">
          <div>
            <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2">
              <TrendingUp className="h-5 w-5 text-rss-green-phosphor" />
              {t('Actividad de traducción')}
            </h2>
            <p className="text-xs text-rss-text-secondary mt-1">
              {t('{{count}} traducciones · {{items}} elementos procesados', {
                count: formatNumber(totalActivity),
                items: formatNumber(totalItems),
              })}
            </p>
          </div>
          <div className="flex gap-1">
            {(['12h', '24h', '2d', '3d'] as const).map((range) => (
              <button
                key={range}
                onClick={() => setTimeRange(range)}
                className={`px-3 py-1.5 text-xs font-mono rounded transition-all ${
                  timeRange === range
                    ? 'bg-rss-green-bright text-white'
                    : 'bg-rss-bg-secondary text-rss-text-secondary hover:bg-rss-green-dim'
                }`}
              >
                {range}
              </button>
            ))}
          </div>
        </div>
        
        <div className="h-32">
          <MiniBarChart data={activityData} color="#47B881" />
        </div>
        
        <div className="flex justify-between mt-2 text-xs font-mono text-rss-text-secondary">
          {activityData.slice(0, 1).map(d => <span key={d.hour}>{d.hour}</span>)}
          <span>{t('Ahora')}</span>
        </div>
      </div>

      {/* Main Content Grid: mapa mundial + ranking de países */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        <div className="panel lg:col-span-2">
          <div className="flex items-start justify-between mb-4">
            <div>
              <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2">
                <MapPin className="h-5 w-5 text-rss-green-phosphor" />
                {t('Cobertura global')}
              </h2>
              <p className="text-xs text-rss-text-secondary mt-1">
                {t('Distribución geográfica de las noticias indexadas. Pasa el cursor por un país y pulsa para filtrar el buscador.')}
              </p>
            </div>
            <Link
              to="/feeds"
              className="text-xs text-rss-green-phosphor hover:text-rss-green-dim whitespace-nowrap"
            >
              {t('Ver fuentes')} →
            </Link>
          </div>
          <div className="h-72 sm:h-80 xl:h-[26rem]">
            <WorldMap
              countries={mapCountries}
              selectedCountry={selectedCountry}
              onCountryClick={handleCountryClick}
              maxCount={maxCountryCount}
            />
          </div>
        </div>

        <div className="panel">
          <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2 mb-4">
            <MapPin className="h-5 w-5 text-rss-green-phosphor" />
            {t('Países con más cobertura')}
          </h2>
          <div className="space-y-2">
            {(stats?.top_countries || []).slice(0, 10).map((country, idx) => (
              <button
                key={country.pais_id}
                onClick={() => handleCountryClick(country.pais_id)}
                className="w-full flex items-center gap-3 rounded-lg px-2 py-1.5 text-left hover:bg-rss-bg-secondary transition-colors"
              >
                <span className="w-4 text-xs font-mono text-rss-text-secondary">{idx + 1}</span>
                <span className="flex-1 truncate text-sm text-rss-text-primary">{country.pais_nombre}</span>
                <span className="w-20 h-1.5 shrink-0 bg-rss-bg-secondary border border-rss-border rounded-full overflow-hidden">
                  <span
                    className="block h-full rounded-full bg-rss-green-bright"
                    style={{ width: `${Math.max(3, (country.count / maxCountryCount) * 100)}%` }}
                  />
                </span>
                <span className="w-16 text-right text-xs font-mono text-rss-text-secondary">
                  {formatNumber(country.count)}
                </span>
              </button>
            ))}
            {(!stats?.top_countries || stats.top_countries.length === 0) && (
              <p className="text-xs text-rss-text-secondary py-6 text-center">{t('Sin datos de cobertura todavía')}</p>
            )}
          </div>
        </div>
      </div>

      {/* Main Content Grid */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* Languages */}
        <div className="panel">
          <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2 mb-4">
            <Languages className="h-5 w-5 text-rss-green-phosphor" />
            {t('Idiomas')}
          </h2>
          <div className="space-y-3">
            {stats?.top_languages?.slice(0, 8).map((lang) => (
              <LanguageBar 
                key={lang.lang} 
                lang={lang.lang} 
                count={lang.count} 
                max={maxLangCount}
                flag={getLanguageFlag(lang.lang)}
              />
            ))}
          </div>
          {stats?.top_languages && stats.top_languages.length > 8 && (
            <p className="text-xs text-rss-text-secondary mt-3 text-center">
              {t('+{{count}} idiomas más', { count: stats.top_languages.length - 8 })}
            </p>
          )}
        </div>

        {/* Categories */}
        <div className="panel">
          <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2 mb-4">
            <Activity className="h-5 w-5 text-rss-green-phosphor" />
            {t('Categorías')}
          </h2>
          <div className="space-y-3">
            {stats?.top_categories?.slice(0, 8).map((cat, idx) => (
              <CategoryBar 
                key={cat.categoria_id} 
                name={cat.categoria_nombre} 
                count={cat.count} 
                max={maxCatCount}
                color={CATEGORY_COLORS[idx % CATEGORY_COLORS.length]}
              />
            ))}
          </div>
          {stats?.top_categories && stats.top_categories.length > 8 && (
            <p className="text-xs text-rss-text-secondary mt-3 text-center">
              {t('+{{count}} categorías más', { count: stats.top_categories.length - 8 })}
            </p>
          )}
        </div>
      </div>
    </div>
  )
}

// Bandera del idioma como emoji (el país que lo representa). Si no se conoce,
// se devuelve el propio código para no dejar un hueco.
const LANGUAGE_COUNTRY: Record<string, string> = {
  'es': 'ES', 'en': 'GB', 'fr': 'FR', 'de': 'DE', 'it': 'IT',
  'pt': 'PT', 'ru': 'RU', 'zh': 'CN', 'ja': 'JP', 'ar': 'SA',
  'ko': 'KR', 'hi': 'IN', 'tr': 'TR', 'pl': 'PL', 'nl': 'NL',
  'sv': 'SE', 'da': 'DK', 'no': 'NO', 'fi': 'FI', 'cs': 'CZ',
  'hu': 'HU', 'ro': 'RO', 'uk': 'UA', 'el': 'GR', 'he': 'IL',
  'th': 'TH', 'vi': 'VN', 'id': 'ID', 'ms': 'MY', 'fa': 'IR',
}

function flagEmoji(code: string): string {
  if (!/^[A-Za-z]{2}$/.test(code)) return code
  return String.fromCodePoint(
    ...code.toUpperCase().split('').map((c) => 0x1f1e6 + c.charCodeAt(0) - 65),
  )
}

function getLanguageFlag(lang: string): string {
  const code = LANGUAGE_COUNTRY[lang.toLowerCase().split(/[-_]/)[0]]
  return code ? flagEmoji(code) : lang.toUpperCase()
}
