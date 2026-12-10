// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useParams, Link, useNavigate } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { formatDistanceToNow } from 'date-fns'
import { apiService } from '../services/api'
import { ArrowLeft, ExternalLink, Heart, MapPin } from 'lucide-react'
import { WikiTooltip } from '../components/ui/WikiTooltip'
import { ShareButtons } from '../components/ui/ShareButtons'
import { SourceBadge } from '../components/ui/SourceBadge'
import { useApiFavorites } from '../hooks/useApiFavorites'
import { useI18n } from '../i18n/I18nContext'

export function News() {
  const { id } = useParams<{ id: string }>()
  const navigate = useNavigate()
  const { t, dateLocale } = useI18n()
  
  const { data: news, isLoading, error } = useQuery({
    queryKey: ['news', id],
    queryFn: () => apiService.getNewsById(id!),
    enabled: !!id,
  })

  const { data: countries } = useQuery({
    queryKey: ['countries'],
    queryFn: apiService.getCountries,
  })

  const { isFavorite, toggleFavorite, refresh: refreshFavorites } = useApiFavorites()

  const getCountryName = (countryId: number | undefined) => {
    if (!countryId || !countries) return undefined
    const country = countries.find(c => c.id === countryId)
    return country?.nombre
  }

  const countryName = news ? getCountryName(news.pais_id) : undefined

  const handleToggleFavorite = () => {
    if (!id) return
    const newsForToggle = {
      id: news!.id,
      titulo: news!.titulo || news!.title_translated || '',
      resumen: news!.resumen || news!.summary_translated || '',
      url: news!.url,
      fecha: news!.fecha || '',
      imagen_url: news!.imagen_url,
      fuente_nombre: news!.fuente_nombre || '',
    }
    toggleFavorite(newsForToggle)
  }

  if (isLoading) {
    return (
      <div className="flex justify-center py-12">
        <div className="animate-spin rounded-full h-12 w-12 border-b-2 border-primary-50"></div>
      </div>
    )
  }

  if (error || !news) {
    return (
      <div className="text-center py-12">
        <p className="text-rss-red">{t('Error al cargar la noticia')}</p>
        <Link to="/" className="text-rss-green-phosphor hover:text-rss-green-dim mt-4 inline-block">
          {t('Volver al inicio')}
        </Link>
      </div>
    )
  }

  return (
    <div className="space-y-6">
      <Link to="/" className="inline-flex items-center gap-2 text-rss-text-secondary hover:text-rss-green-phosphor">
        <ArrowLeft className="h-4 w-4" />
        {t('Volver')}
      </Link>

      <article className="panel p-8">
        {news.imagen_url && news.imagen_url.trim() && (
          <img src={news.imagen_url} alt={news.titulo} className="w-full h-96 object-cover rounded-xl mb-8" />
        )}
        
        <div className="flex items-center gap-4 text-sm text-rss-text-secondary mb-4 flex-wrap">
          <SourceBadge news={news} onDeleted={() => navigate('/feeds')} />
          <span className="text-rss-text-secondary">•</span>
          <span>
            {news.fecha && formatDistanceToNow(new Date(news.fecha), { addSuffix: true, locale: dateLocale })}
          </span>
          {countryName && (
            <>
              <span className="text-rss-text-secondary">•</span>
              <span className="flex items-center gap-1 text-rss-green-phosphor">
                <MapPin className="h-4 w-4" />
                {countryName}
              </span>
            </>
          )}
        </div>

        <h1 className="text-3xl font-bold text-rss-text-primary mb-4">
          {news.title_translated || news.titulo}
        </h1>

        <p className="text-lg text-rss-text-secondary mb-6">
          {news.summary_translated || news.resumen}
        </p>

        {(news.content_translated || news.contenido) && (
          <p className="text-rss-text-secondary whitespace-pre-wrap leading-relaxed mt-4">
            {news.content_translated || news.contenido}
          </p>
        )}

        <div className="flex flex-wrap gap-4 items-center mt-6 pt-6 border-t border-rss-border">
          <a
            href={news.url}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-2 text-rss-green-phosphor hover:text-rss-green-dim"
          >
            <ExternalLink className="h-4 w-4" />
            {t('Ver original')}
          </a>
          <button
            onClick={handleToggleFavorite}
            className={`inline-flex items-center gap-2 ${id && isFavorite(id) ? 'text-rss-red' : 'text-rss-text-secondary hover:text-rss-red'}`}
          >
            <Heart className={`h-4 w-4 ${id && isFavorite(id) ? 'fill-current' : ''}`} />
            {id && isFavorite(id) ? t('Guardado') : t('Guardar')}
          </button>
          <ShareButtons news={news} size="md" countryName={countryName} />
        </div>

        {news.entities && news.entities.length > 0 && (
          <div className="mt-8 pt-8 border-t border-rss-border">
            <h3 className="text-xl font-bold tracking-tight text-rss-text-primary mb-4">{t('Entidades mencionadas')}</h3>
            <div className="flex flex-wrap gap-2">
              {news.entities.map((ent: any) => (
                <WikiTooltip 
                  key={ent.valor + ent.tipo} 
                  name={ent.valor}
                  summary={ent.wiki_summary}
                  imagePath={ent.image_path}
                  wikiUrl={ent.wiki_url}
                >
                  <span className="inline-flex items-center gap-2 px-3 py-2 rounded-xl text-base bg-rss-bg-secondary border border-rss-border hover:border-rss-green-bright transition-colors cursor-pointer">
                    {ent.image_path && (
                      <img 
                        src={ent.image_path} 
                        alt="" 
                        className="w-8 h-8 rounded-full object-cover border border-rss-border"
                        onError={(e) => e.currentTarget.style.display = 'none'}
                      />
                    )}
                    <span className="font-semibold text-rss-text-primary">{ent.valor}</span>
                    <span className="text-[10px] text-rss-text-secondary font-medium uppercase tracking-wider bg-rss-bg-main px-1.5 py-0.5 rounded border border-rss-border">
                      {ent.tipo}
                    </span>
                  </span>
                </WikiTooltip>
              ))}
            </div>
          </div>
        )}
      </article>
    </div>
  )
}
