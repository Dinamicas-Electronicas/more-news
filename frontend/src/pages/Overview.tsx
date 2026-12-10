// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useMemo, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { apiService, Stats, News } from '../services/api'
import { Link } from 'react-router-dom'
import { 
  Rss, Globe, Users, Network, TrendingUp, AlertTriangle, Clock, 
  Activity, Newspaper, ArrowUp, ArrowDown, Minus
} from 'lucide-react'
import { LineChart } from '../components/LineChart'
import { SourceBadge } from '../components/ui/SourceBadge'
import { useI18n } from '../i18n/I18nContext'

interface MetricCardProps {
  title: string
  value: string | number
  subtitle?: string
  icon: React.ComponentType<{ className?: string }>
  trend?: 'up' | 'down' | 'stable'
  trendValue?: string
  color?: 'green' | 'amber' | 'red' | 'blue'
}

function MetricCard({ title, value, subtitle, icon: Icon, trend, trendValue, color = 'green' }: MetricCardProps) {
  const colorClasses = {
    green: 'text-rss-green-phosphor',
    amber: 'text-rss-amber',
    red: 'text-rss-red',
    blue: 'text-rss-blue',
  }

  return (
    <div className="panel">
      <div className="flex items-start justify-between mb-3">
        <div className="p-2 rounded-lg bg-rss-bg-secondary">
          <Icon className={`w-5 h-5 ${colorClasses[color]}`} />
        </div>
        {trend && (
          <div className={`flex items-center gap-1 text-xs font-mono ${
            trend === 'up' ? 'text-rss-green-phosphor' : trend === 'down' ? 'text-rss-red' : 'text-rss-text-secondary'
          }`}>
            {trend === 'up' && <ArrowUp className="w-3 h-3" />}
            {trend === 'down' && <ArrowDown className="w-3 h-3" />}
            {trend === 'stable' && <Minus className="w-3 h-3" />}
            {trendValue && <span>{trendValue}</span>}
          </div>
        )}
      </div>
      <div className="metric text-3xl">{value}</div>
      <div className="metric-label mt-1">{title}</div>
      {subtitle && (
        <p className="text-xs text-rss-text-secondary mt-1 leading-snug">{subtitle}</p>
      )}
    </div>
  )
}

interface Alert {
  id: number
  valor: string
  tipo: string
  hits: number
  ratio: number
  created_at: string
}

type CountryRange = 'all' | 'month' | '24h'

interface CountryRow {
  pais_id: number
  pais_nombre: string
  count: number
  sources?: Array<{ nombre: string; count: number }>
}

export function Overview() {
  const { t, formatNumber, formatDate, locale } = useI18n()
  const [countryRange, setCountryRange] = useState<CountryRange>('all')

  const { data: stats, isLoading: statsLoading } = useQuery<Stats>({
    queryKey: ['stats'],
    queryFn: () => apiService.getStats(),
    refetchInterval: 60000,
  })

  const { data: allCountries } = useQuery({
    queryKey: ['countries-all'],
    queryFn: () => apiService.getCountries(),
  })

  // Red de seguridad: si /stats devuelve 0 fuentes (caché envenenada o una
  // instalación recién arrancada), se consulta el listado real de fuentes
  // activas. Así el panel no muestra "0" cuando sí hay feeds.
  const missingActiveFeeds = !statsLoading && !(stats?.active_feeds || stats?.total_feeds)
  const { data: activeFeedsFallback } = useQuery({
    queryKey: ['active-feeds-count'],
    queryFn: () => apiService.getFeeds({ activo: 'true', per_page: 1 }),
    enabled: missingActiveFeeds,
    refetchInterval: 60000,
  })

  const { data: alerts } = useQuery<{ alertas: Alert[]; total: number; nuevas: number }>({
    queryKey: ['alerts-overview'],
    queryFn: () => apiService.getAlertas({ limit: 5 }),
    refetchInterval: 30000,
  })

  const { data: newsData } = useQuery({
    queryKey: ['news-overview'],
    queryFn: () => apiService.getNews({ per_page: 10 }),
  })

  const totalCountries = allCountries?.length || 0
  const activeCountriesWithNews = stats?.map_countries?.length || stats?.top_countries?.length || 0
  const countriesWithoutNews = Math.max(totalCountries - activeCountriesWithNews, 0)
  const activeFeeds = stats?.active_feeds || stats?.total_feeds || activeFeedsFallback?.total || 0
  const newsLast24h = stats?.news_last_24h ?? stats?.news_today ?? 0

  const recentNews: News[] = newsData?.news || []

  // Actividad de noticias: se prefiere el detalle por minuto (nuevo endpoint)
  // y se cae a las estadísticas horarias si el backend es antiguo.
  const activityData = useMemo(() => {
    if (stats?.news_activity_24h?.length) {
      return stats.news_activity_24h.map((point) => ({
        fecha: point.minute.replace('T', ' '),
        count: point.count,
      }))
    }
    return (stats?.translation_stats_24h || []).map((point) => ({
      fecha: point.hour,
      count: point.total,
    }))
  }, [stats])

  const activityTotal = useMemo(
    () => activityData.reduce((sum, point) => sum + point.count, 0),
    [activityData],
  )

  const countryData: CountryRow[] = useMemo(() => {
    switch (countryRange) {
      case '24h':
        return (stats?.top_countries_24h?.length ? stats.top_countries_24h : stats?.top_countries) || []
      case 'month':
        return (stats?.top_countries_month?.length ? stats.top_countries_month : stats?.top_countries) || []
      default:
        return stats?.top_countries || []
    }
  }, [countryRange, stats])

  const countryRangeLabel =
    countryRange === '24h' ? t('Últimas 24 h') : countryRange === 'month' ? t('Último mes') : t('Todo el tiempo')

  const countryRangeTotal = useMemo(
    () => countryData.reduce((sum, country) => sum + country.count, 0),
    [countryData],
  )

  const maxCountryCount = countryData[0]?.count || 1

  return (
    <div className="space-y-6">
      {/* Page Header */}
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-rss-text-primary">{t('Resumen de inteligencia')}</h1>
          <p className="text-sm text-rss-text-secondary mt-1">
            {t('Monitorización en tiempo real de la actividad informativa global')}
          </p>
        </div>
        <div className="flex items-center gap-2 text-xs font-mono text-rss-text-secondary">
          <Clock className="w-4 h-4" />
          <span>{t('Última actualización')}: {new Date().toLocaleTimeString(locale)}</span>
        </div>
      </div>

      {/* Metrics Grid */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <MetricCard
          title={t('Noticias')}
          value={stats?.total_news?.toLocaleString(locale) || '—'}
          icon={Newspaper}
          color="green"
        />
        <MetricCard
          title={t('Últimas 24 h')}
          value={newsLast24h.toLocaleString(locale)}
          icon={Activity}
          color="green"
        />
        <MetricCard
          title={t('Fuentes activas')}
          value={activeFeeds.toLocaleString(locale)}
          icon={Rss}
          color="blue"
        />
        <MetricCard
          title={t('Países')}
          value={totalCountries ? formatNumber(totalCountries) : '—'}
          subtitle={
            totalCountries
              ? `${t('{{count}} países con noticias', { count: formatNumber(activeCountriesWithNews) })} · ${t('{{count}} sin noticias', { count: formatNumber(countriesWithoutNews) })}`
              : undefined
          }
          icon={Globe}
          color="green"
        />
      </div>

      {/* Secondary Metrics */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <MetricCard
          title={t('Traducciones')}
          value={stats?.translations_done?.toLocaleString(locale) || '—'}
          icon={Network}
          color="green"
        />
        <MetricCard
          title={t('Pendientes')}
          value={stats?.translations_pending?.toLocaleString(locale) || '—'}
          icon={Clock}
          color="amber"
        />
        <MetricCard
          title={t('Alertas activas')}
          value={(alerts?.total || 0).toLocaleString(locale)}
          icon={AlertTriangle}
          color="red"
        />
        <MetricCard
          title={t('Idiomas')}
          value={stats?.top_languages?.length || '—'}
          icon={Users}
          color="blue"
        />
      </div>

      {/* Main Content Grid */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        {/* Activity Chart */}
        <div className="lg:col-span-2 panel">
          <div className="panel-header">
            <h2 className="panel-title flex items-center gap-2">
              <TrendingUp className="w-4 h-4" />
              {t('Actividad informativa por minuto (24 h)')}
            </h2>
            <Link to="/stats" className="text-xs text-rss-green-phosphor hover:text-rss-green-dim">
              {t('Ver detalles')} →
            </Link>
          </div>
          <div className="h-64">
            <LineChart 
              series={[{
                valor: t('Noticias'),
                data: activityData,
                count: activityTotal,
              }]}
            />
          </div>
        </div>

        {/* Top Countries */}
        <div className="panel">
          <div className="panel-header flex-wrap gap-2">
            <h2 className="panel-title flex items-center gap-2">
              <Globe className="w-4 h-4" />
              {t('Países con más cobertura')}
            </h2>
            <div className="flex gap-1" role="tablist" aria-label={t('Periodo')}>
              {([
                ['all', t('Todo el tiempo')],
                ['month', t('Último mes')],
                ['24h', t('Últimas 24 h')],
              ] as Array<[CountryRange, string]>).map(([range, label]) => (
                <button
                  key={range}
                  type="button"
                  role="tab"
                  aria-selected={countryRange === range}
                  onClick={() => setCountryRange(range)}
                  className={`px-2 py-1 rounded text-[10px] font-mono transition-colors ${
                    countryRange === range
                      ? 'bg-rss-green-dim text-rss-green-phosphor'
                      : 'bg-rss-bg-secondary text-rss-text-secondary hover:text-rss-text-primary'
                  }`}
                >
                  {label}
                </button>
              ))}
            </div>
          </div>
          <p className="text-[11px] font-mono text-rss-text-secondary mb-3">
            {countryRangeLabel} · {t('{{count}} noticias', { count: formatNumber(countryRangeTotal) })}
          </p>
          <div className="space-y-3">
            {countryData.slice(0, 6).map((country, idx) => (
              <div key={country.pais_id} className="flex items-center gap-3">
                <span className="w-6 text-xs font-mono text-rss-text-secondary">{idx + 1}</span>
                <div className="flex-1 min-w-0">
                  <p className="text-sm font-medium text-rss-text-primary truncate">{country.pais_nombre}</p>
                  {countryRange === 'all' && country.sources?.length ? (
                    <p className="text-[10px] text-rss-text-secondary truncate" title={country.sources.map(s => `${s.nombre} (${s.count})`).join(' · ')}>
                      {country.sources.slice(0, 2).map(s => `${s.nombre} (${s.count})`).join(' · ')}
                    </p>
                  ) : null}
                  <div className="mt-1 h-1.5 bg-rss-bg-secondary rounded-full overflow-hidden">
                    <div 
                      className="h-full bg-rss-green-bright rounded-full"
                      style={{ width: `${Math.min((country.count / maxCountryCount) * 100, 100)}%` }}
                    />
                  </div>
                </div>
                <span className="text-xs font-mono text-rss-text-secondary">{formatNumber(country.count)}</span>
              </div>
            ))}
            {!countryData.length && (
              <p className="text-sm text-rss-text-secondary text-center py-4">{t('Sin datos disponibles')}</p>
            )}
          </div>
        </div>
      </div>

      {/* Bottom Grid */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* Recent Alerts */}
        <div className="panel">
          <div className="panel-header">
            <h2 className="panel-title flex items-center gap-2">
              <AlertTriangle className="w-4 h-4" />
              {t('Alertas recientes')}
            </h2>
            <Link to="/alertas" className="text-xs text-rss-green-phosphor hover:text-rss-green-dim">
              {t('Ver todas')} →
            </Link>
          </div>
          <div className="space-y-3">
            {alerts?.alertas?.slice(0, 5).map((alert) => (
              <Link 
                key={alert.id}
                to={`/analisis?entity=${encodeURIComponent(alert.valor)}`}
                className="flex items-start gap-3 p-3 rounded-lg bg-rss-bg-secondary hover:bg-rss-green-dim/50 transition-colors"
              >
                <div className={`
                  w-8 h-8 rounded-lg flex items-center justify-center flex-shrink-0
                  ${alert.tipo === 'persona' ? 'bg-rss-green-dim' :
                    alert.tipo === 'lugar' ? 'bg-blue-50' :
                    alert.tipo === 'organizacion' ? 'bg-amber-50' :
                    'bg-rss-bg-main'}
                `}>
                  {alert.tipo === 'persona' && <Users className="w-4 h-4 text-rss-green-phosphor" />}
                  {alert.tipo === 'lugar' && <Globe className="w-4 h-4 text-rss-blue" />}
                  {alert.tipo === 'organizacion' && <Network className="w-4 h-4 text-rss-amber" />}
                  {alert.tipo === 'tema' && <TrendingUp className="w-4 h-4 text-rss-text-secondary" />}
                </div>
                <div className="flex-1 min-w-0">
                  <p className="text-sm font-medium text-rss-text-primary truncate">{alert.valor}</p>
                  <div className="flex items-center gap-3 mt-1">
                    <span className="text-xs font-mono text-rss-text-secondary">{alert.hits} {t('Impactos')}</span>
                    <span className="text-xs font-mono text-rss-amber">{(alert.ratio || 0).toFixed(1)}x</span>
                  </div>
                </div>
                <span className="text-[10px] font-mono text-rss-text-secondary whitespace-nowrap">
                  {formatDate(alert.created_at, { day: '2-digit', month: 'short' })}
                </span>
              </Link>
            ))}
            {!alerts?.alertas?.length && (
              <p className="text-sm text-rss-text-secondary text-center py-4">{t('No hay alertas activas')}</p>
            )}
          </div>
        </div>

        {/* Recent News */}
        <div className="panel">
          <div className="panel-header">
            <h2 className="panel-title flex items-center gap-2">
              <Newspaper className="w-4 h-4" />
              {t('Últimas noticias')}
            </h2>
            <Link to="/" className="text-xs text-rss-green-phosphor hover:text-rss-green-dim">
              {t('Ver todas')} →
            </Link>
          </div>
          <div className="space-y-2">
            {recentNews.slice(0, 6).map((news) => (
              <Link
                key={news.id}
                to={`/news/${news.id}`}
                className="flex items-start gap-3 p-2 rounded-lg hover:bg-rss-bg-secondary transition-colors group"
              >
                <div className="flex-1 min-w-0">
                  <p className="text-sm text-rss-text-primary line-clamp-2 group-hover:text-rss-green-phosphor transition-colors">
                    {news.title_translated || news.titulo}
                  </p>
                  <div className="flex items-center gap-2 mt-1">
                    <SourceBadge news={news} />
                    <span className="text-[10px] text-rss-text-secondary">•</span>
                    <span className="text-[10px] font-mono text-rss-text-secondary uppercase">{news.lang_translated || 'ES'}</span>
                  </div>
                </div>
                <span className="text-[10px] font-mono text-rss-text-secondary whitespace-nowrap">
                  {formatDate(news.fecha, { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' })}
                </span>
              </Link>
            ))}
            {!recentNews.length && (
              <p className="text-sm text-rss-text-secondary text-center py-4">{t('No hay noticias recientes')}</p>
            )}
          </div>
        </div>
      </div>
    </div>
  )
}
