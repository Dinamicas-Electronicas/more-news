// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useMemo, useState } from 'react'
import { WORLD_PATHS, WORLD_VIEWBOX } from './worldMapPaths'
import { useI18n } from '../../i18n/I18nContext'

export interface CountryCoverage {
  pais_id: number
  pais_nombre: string
  iso2?: string
  count: number
}

interface WorldMapProps {
  countries: CountryCoverage[]
  selectedCountry?: number
  onCountryClick?: (countryId: number) => void
  maxCount?: number
}

// Paleta de cobertura (verde fósforo de la marca, de menos a más).
const LEVELS = [
  { min: 0.75, color: '#166534', label: 'Alta' },
  { min: 0.5, color: '#15803d', label: 'Media-alta' },
  { min: 0.25, color: '#34a35c', label: 'Media' },
  { min: 0.05, color: '#86d3a1', label: 'Baja' },
]
// Los países sin cobertura van en gris muy claro: el mapa se lee sobre el
// panel blanco y el verde (cobertura) destaca sin competir con el fondo.
const NO_DATA = '#e3ebe6'
const LAND_STROKE = '#cfdcd4'

function normalize(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .trim()
}

// Respaldo para respuestas antiguas del API (sin iso2): nombre del país en
// español o inglés -> ISO alfa-2.
const NAME_TO_CODE: Record<string, string> = {}
for (const c of WORLD_PATHS) {
  NAME_TO_CODE[normalize(c.name)] = c.id
  NAME_TO_CODE[normalize(c.en)] = c.id
}

export function WorldMap({ countries, selectedCountry, onCountryClick, maxCount }: WorldMapProps) {
  const { t, formatNumber } = useI18n()
  const [hovered, setHovered] = useState<CountryCoverage | null>(null)
  const [hoveredCode, setHoveredCode] = useState<string | null>(null)

  const byCode = useMemo(() => {
    const map = new Map<string, CountryCoverage>()
    for (const c of countries ?? []) {
      if (!c) continue
      const code = (c.iso2 || '').toLowerCase() || NAME_TO_CODE[normalize(c.pais_nombre || '')]
      if (!code) continue
      const prev = map.get(code)
      // Nos quedamos con el mayor si el nombre del país se repite.
      if (!prev || c.count > prev.count) map.set(code, c)
    }
    return map
  }, [countries])

  const effectiveMax = useMemo(() => {
    if (maxCount && maxCount > 0) return maxCount
    return Math.max(1, ...Array.from(byCode.values(), (c) => c.count))
  }, [byCode, maxCount])

  const colorFor = (count: number): string => {
    if (!count) return NO_DATA
    const ratio = count / effectiveMax
    for (const level of LEVELS) {
      if (ratio >= level.min) return level.color
    }
    return LEVELS[LEVELS.length - 1].color
  }

  const withData = byCode.size
  const activeCode = hoveredCode

  return (
    <div className="relative w-full h-full bg-rss-bg-main rounded-lg overflow-hidden border border-rss-border">
      <svg
        viewBox={WORLD_VIEWBOX}
        className="w-full h-full"
        preserveAspectRatio="xMidYMid meet"
        role="img"
        aria-label={t('Mapa mundial de cobertura por país')}
      >
        <rect x="0" y="0" width="1000" height="520" fill="#f7fbf9" />
        {WORLD_PATHS.map((country) => {
          const data = byCode.get(country.id)
          const count = data?.count ?? 0
          const isSelected = data && selectedCountry === data.pais_id
          const isHovered = activeCode === country.id
          const clickable = Boolean(data && onCountryClick)
          return (
            <path
              key={country.id}
              d={country.d}
              fill={colorFor(count)}
              stroke={isSelected || isHovered ? '#0f5132' : LAND_STROKE}
              strokeWidth={isSelected ? 1.6 : isHovered ? 1 : 0.4}
              className={clickable ? 'cursor-pointer' : 'cursor-default'}
              style={{ transition: 'fill 150ms linear' }}
              onMouseEnter={() => {
                setHoveredCode(country.id)
                setHovered(data ?? null)
              }}
              onMouseLeave={() => {
                setHoveredCode(null)
                setHovered(null)
              }}
              onClick={() => data && onCountryClick?.(data.pais_id)}
            >
              <title>
                {country.name}
                {data
                  ? `: ${t('{{count}} noticias', { count: formatNumber(count) })}`
                  : ` ${t('(sin cobertura)')}`}
              </title>
            </path>
          )
        })}
      </svg>

      {/* Tarjeta flotante con el país bajo el cursor */}
      {hovered && (
        <div className="absolute top-3 left-3 rounded-lg border border-rss-border bg-rss-bg-panel/95 px-3 py-2 shadow-lg pointer-events-none">
          <div className="text-sm font-semibold text-rss-text-primary">{hovered.pais_nombre}</div>
          <div className="text-xs font-mono text-primary-50">
            {t('{{count}} noticias', { count: formatNumber(hovered.count) })}
          </div>
          <div className="text-[11px] text-rss-text-secondary">
            {t('{{percent}}% del total', {
              percent: formatNumber(
                Math.round((hovered.count / Math.max(1, totalCount(countries))) * 1000) / 10,
              ),
            })}
          </div>
        </div>
      )}

      {/* Leyenda */}
      <div className="absolute bottom-3 left-3 rounded-lg border border-rss-border bg-rss-bg-panel/90 backdrop-blur-sm px-3 py-2">
        <div className="text-[10px] font-mono uppercase tracking-wider text-rss-text-secondary mb-1">
          {t('Cobertura')}
        </div>
        <div className="flex flex-col gap-0.5">
          {[...LEVELS].reverse().map((level) => (
            <div key={level.label} className="flex items-center gap-2">
              <span className="w-3 h-2.5 rounded-sm" style={{ backgroundColor: level.color }} />
              <span className="text-[11px] text-rss-text-secondary">{t(level.label)}</span>
            </div>
          ))}
          <div className="flex items-center gap-2">
            <span className="w-3 h-2.5 rounded-sm" style={{ backgroundColor: NO_DATA }} />
            <span className="text-[11px] text-rss-text-secondary">{t('Sin datos')}</span>
          </div>
        </div>
      </div>

      {/* Resumen */}
      <div className="absolute top-3 right-3 rounded-lg border border-rss-border bg-rss-bg-panel/90 backdrop-blur-sm px-3 py-2 text-right">
        <div className="text-lg font-bold font-mono text-rss-text-primary leading-none">{formatNumber(withData)}</div>
        <div className="text-[10px] font-mono uppercase tracking-wider text-rss-text-secondary">
          {t('países con cobertura')}
        </div>
      </div>
    </div>
  )
}

function totalCount(countries: CountryCoverage[]): number {
  return (countries ?? []).reduce((sum, c) => sum + (c?.count ?? 0), 0)
}

export { NAME_TO_CODE }
