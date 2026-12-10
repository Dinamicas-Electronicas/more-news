// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState, useRef } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { apiService, Feed, Category, Country } from '../services/api'
import { Plus, Trash2, ExternalLink, Upload, Download, RefreshCw, Power, PowerOff, AlertCircle, Trash, Languages, CheckSquare, Square } from 'lucide-react'
import { useI18n } from '../i18n/I18nContext'

function feedHost(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./, '')
  } catch {
    return url
  }
}

function feedIcon(url: string): string {
  const host = feedHost(url)
  return `https://www.google.com/s2/favicons?domain=${encodeURIComponent(host)}&sz=64`
}

function flagEmoji(iso2?: string): string {
  if (!iso2 || !/^[A-Za-z]{2}$/.test(iso2)) return ''
  return String.fromCodePoint(
    ...iso2.toUpperCase().split('').map((c) => 0x1f1e6 + c.charCodeAt(0) - 65),
  )
}

function SourceIcon({ url, name }: { url: string; name: string }) {
  const [failed, setFailed] = useState(false)
  if (failed) {
    return (
      <span className="h-9 w-9 rounded-lg bg-rss-green-dim text-rss-green-phosphor flex items-center justify-center font-bold shrink-0">
        {name.charAt(0).toUpperCase()}
      </span>
    )
  }
  return (
    <img
      src={feedIcon(url)}
      alt=""
      loading="lazy"
      onError={() => setFailed(true)}
      className="h-9 w-9 rounded-lg object-contain bg-rss-bg-secondary border border-rss-border p-1 shrink-0"
    />
  )
}

export function Feeds() {
  const { t, locale } = useI18n()
  const queryClient = useQueryClient()
  const [showAddForm, setShowAddForm] = useState(false)
  const [newFeed, setNewFeed] = useState({ nombre: '', url: '', descripcion: '', categoria_id: '', pais_id: '', idioma: '' })
  const [filtroActivo, setFiltroActivo] = useState('')
  const [filtroCategoria, setFiltroCategoria] = useState('')
  const [filtroPais, setFiltroPais] = useState('')
  const [page, setPage] = useState(1)
  const fileInputRef = useRef<HTMLInputElement>(null)
  const [importResult, setImportResult] = useState<{ imported: number; skipped: number; failed: number; message: string } | null>(null)
  // Seleccion multiple para montar la lista de canales ya en espanol.
  const [selected, setSelected] = useState<number[]>([])
  // Busqueda simple por nombre/URL de la fuente.
  const [busqueda, setBusqueda] = useState('')

  const { data: feedsData, isLoading } = useQuery({
    queryKey: ['feeds', filtroActivo, filtroCategoria, filtroPais, page, busqueda],
    queryFn: () => apiService.getFeeds({
      activo: filtroActivo || undefined,
      categoria_id: filtroCategoria || undefined,
      pais_id: filtroPais || undefined,
      q: busqueda || undefined,
      page,
      per_page: 50,
    }),
  })

  const { data: categorias } = useQuery({
    queryKey: ['categories'],
    queryFn: apiService.getCategories,
  })

  const { data: paises } = useQuery({
    queryKey: ['countries'],
    queryFn: apiService.getCountries,
  })

  const createFeed = useMutation({
    mutationFn: apiService.createFeed,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
      setShowAddForm(false)
      setNewFeed({ nombre: '', url: '', descripcion: '', categoria_id: '', pais_id: '', idioma: '' })
    },
  })

  const deleteFeed = useMutation({
    mutationFn: apiService.deleteFeed,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
    },
  })

  const toggleFeed = useMutation({
    mutationFn: apiService.toggleFeed,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
    },
  })

  const reactivateFeed = useMutation({
    mutationFn: apiService.reactivateFeed,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
    },
  })

  const setFeedTraducido = useMutation({
    mutationFn: ({ id, traducido }: { id: number; traducido: boolean }) =>
      apiService.setFeedTraducido(id, traducido),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
    },
  })

  const bulkTraducido = useMutation({
    mutationFn: ({ ids, traducido }: { ids: number[]; traducido: boolean }) =>
      apiService.bulkSetFeedsTraducido(ids, traducido),
    onSuccess: () => {
      setSelected([])
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
    },
  })

  const toggleSelected = (id: number) => {
    setSelected((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  const bulkDelete = useMutation({
    mutationFn: (params: { ids?: number[]; q?: string }) => apiService.bulkDeleteFeeds(params),
    onSuccess: (data) => {
      setSelected([])
      setBusqueda('')
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
      queryClient.invalidateQueries({ queryKey: ['news'] })
      alert(
        t('Se han eliminado {{feeds}} fuentes y {{news}} noticias.', {
          feeds: data.feeds_deleted,
          news: data.noticias_deleted,
        }),
      )
    },
  })

  const importFeeds = useMutation({
    mutationFn: apiService.importFeeds,
    onSuccess: (data) => {
      setImportResult(data)
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
    },
    onError: (error: any) => {
      const message = error?.response?.status === 401 
        ? t('Debes iniciar sesión para importar archivos')
        : error?.response?.data?.error || t('Error al importar el archivo')
      setImportResult({ imported: 0, skipped: 0, failed: 0, message })
    },
  })

  const deleteInactiveFeeds = useMutation({
    mutationFn: async ({ paisId }: { paisId?: string }) => {
      return apiService.deleteInactiveFeeds(paisId)
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['feeds'] })
    },
  })

  const handleExport = async () => {
    try {
      const blob = await apiService.exportFeeds({
        activo: filtroActivo || undefined,
        categoria_id: filtroCategoria || undefined,
        pais_id: filtroPais || undefined,
      })
      const url = window.URL.createObjectURL(blob)
      const a = document.createElement('a')
      a.href = url
      a.download = 'feeds_export.csv'
      document.body.appendChild(a)
      a.click()
      window.URL.revokeObjectURL(url)
      document.body.removeChild(a)
    } catch (error) {
      console.error('Export failed:', error)
    }
  }

  const handleImport = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    if (file) {
      importFeeds.mutate(file)
      if (fileInputRef.current) {
        fileInputRef.current.value = ''
      }
    }
  }

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    createFeed.mutate({
      nombre: newFeed.nombre,
      url: newFeed.url,
      descripcion: newFeed.descripcion || undefined,
      categoria_id: newFeed.categoria_id ? parseInt(newFeed.categoria_id) : undefined,
      pais_id: newFeed.pais_id ? parseInt(newFeed.pais_id) : undefined,
      idioma: newFeed.idioma || undefined,
    })
  }

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-rss-text-primary">{t('Gestión de fuentes')}</h1>
          <p className="text-sm text-rss-text-secondary mt-1">{t('Monitorización y configuración de fuentes RSS')}</p>
        </div>
        <div className="flex items-center gap-2 flex-wrap">
          <button onClick={() => fileInputRef.current?.click()} className="btn-secondary flex items-center gap-2">
            <Upload className="h-4 w-4" />
            {t('Importar CSV')}
          </button>
          <input
            ref={fileInputRef}
            type="file"
            accept=".csv"
            onChange={handleImport}
            className="hidden"
          />
          <button onClick={handleExport} className="btn-secondary flex items-center gap-2">
            <Download className="h-4 w-4" />
            {t('Exportar')}
          </button>
          <button onClick={() => setShowAddForm(!showAddForm)} className="btn-primary flex items-center gap-2">
            <Plus className="h-4 w-4" />
            {t('Añadir fuente')}
          </button>
        </div>
      </div>

      {importResult && (
        <div className={`panel ${importResult.failed > 0 || importResult.message.includes('Error') || importResult.message.includes('logged') ? 'border-rss-red/50' : 'border-primary-50/50'}`}>
          <p className={importResult.failed > 0 || importResult.message.includes('Error') || importResult.message.includes('logged') ? 'text-rss-red' : 'text-primary-50'}>
            {importResult.message}
          </p>
          {importResult.imported > 0 && (
            <p className="text-sm text-rss-text-secondary mt-1">
              {t('Importado')}: {importResult.imported}, {t('Omitido')}: {importResult.skipped}, {t('Fallido')}: {importResult.failed}
            </p>
          )}
          <button onClick={() => setImportResult(null)} className="text-sm text-rss-text-secondary underline mt-2">
            {t('Cerrar')}
          </button>
        </div>
      )}

      <div className="panel">
        <div className="flex flex-wrap gap-4 items-center">
          <div className="flex-1 min-w-[240px]">
            <input
              type="search"
              value={busqueda}
              onChange={(e) => { setBusqueda(e.target.value); setPage(1) }}
              placeholder={t('Buscar fuente por nombre o URL (p. ej. wikipedia)')}
              className="input w-full"
              title={t('Búsqueda simple sobre el nombre, la descripción y la URL de la fuente')}
            />
          </div>
          <select
            value={filtroActivo}
            onChange={(e) => { setFiltroActivo(e.target.value); setPage(1) }}
            className="input w-auto"
          >
            <option value="">{t('Todos')}</option>
            <option value="true">{t('Activas')}</option>
            <option value="false">{t('Inactivas')}</option>
          </select>
          <select
            value={filtroCategoria}
            onChange={(e) => { setFiltroCategoria(e.target.value); setPage(1) }}
            className="input w-auto"
          >
            <option value="">{t('Todas las categorías')}</option>
            {categorias?.map((cat) => (
              <option key={cat.id} value={cat.id}>{cat.nombre}</option>
            ))}
          </select>
          <select
            value={filtroPais}
            onChange={(e) => { setFiltroPais(e.target.value); setPage(1) }}
            className="input w-auto"
          >
            <option value="">{t('Todos los países')}</option>
            {paises?.map((pais) => (
              <option key={pais.id} value={pais.id}>{pais.nombre}</option>
            ))}
          </select>
          {filtroActivo === 'false' && filtroPais && (
            <button
              onClick={() => {
                if (confirm(t('¿Eliminar todas las fuentes inactivas del país seleccionado? ({{count}} fuentes)', { count: feedsData?.total || 0 }))) {
                  deleteInactiveFeeds.mutate({ paisId: filtroPais })
                }
              }}
              disabled={deleteInactiveFeeds.isPending}
              className="btn-secondary flex items-center gap-2 border-rss-red/50 text-rss-red"
            >
              <Trash className="h-4 w-4" />
              {deleteInactiveFeeds.isPending ? t('Eliminando...') : t('Eliminar todas las inactivas')}
            </button>
          )}
        </div>
      </div>

      {showAddForm && (
        <form onSubmit={handleSubmit} className="panel">
          <h2 className="text-lg font-semibold text-rss-text-primary mb-4">{t('Nueva fuente')}</h2>
          <div className="space-y-4">
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              <input
                type="text"
                placeholder={t('Nombre *')}
                value={newFeed.nombre}
                onChange={(e) => setNewFeed({ ...newFeed, nombre: e.target.value })}
                className="input"
                required
              />
              <input
                type="url"
                placeholder={t('URL del feed RSS *')}
                value={newFeed.url}
                onChange={(e) => setNewFeed({ ...newFeed, url: e.target.value })}
                className="input"
                required
              />
            </div>
            <input
              type="text"
              placeholder={t('Descripción')}
              value={newFeed.descripcion}
              onChange={(e) => setNewFeed({ ...newFeed, descripcion: e.target.value })}
              className="input"
            />
            <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
              <select
                value={newFeed.categoria_id}
                onChange={(e) => setNewFeed({ ...newFeed, categoria_id: e.target.value })}
                className="input"
              >
                <option value="">{t('Categoría')}</option>
                {categorias?.map((cat) => (
                  <option key={cat.id} value={cat.id}>{cat.nombre}</option>
                ))}
              </select>
              <select
                value={newFeed.pais_id}
                onChange={(e) => setNewFeed({ ...newFeed, pais_id: e.target.value })}
                className="input"
              >
                <option value="">{t('País')}</option>
                {paises?.map((pais) => (
                  <option key={pais.id} value={pais.id}>{pais.nombre}</option>
                ))}
              </select>
              <input
                type="text"
                placeholder={t('Idioma (p. ej. es, en, fr)')}
                value={newFeed.idioma}
                onChange={(e) => setNewFeed({ ...newFeed, idioma: e.target.value })}
                className="input"
              />
            </div>
            <div className="flex gap-2">
              <button type="submit" className="btn-primary" disabled={createFeed.isPending}>
                {createFeed.isPending ? t('Añadiendo...') : t('Añadir')}
              </button>
              <button type="button" onClick={() => setShowAddForm(false)} className="btn-secondary">
                {t('Cancelar')}
              </button>
            </div>
          </div>
        </form>
      )}

      <div className="text-sm text-rss-text-secondary">
        {t('Total: {{count}} fuentes', { count: feedsData?.total || 0 })}
      </div>

      {selected.length > 0 && (
        <div className="panel flex flex-wrap items-center gap-3 text-sm">
          <span className="text-rss-text-primary">
            {selected.length === 1
              ? t('{{count}} canal seleccionado', { count: selected.length })
              : t('{{count}} canales seleccionados', { count: selected.length })}
          </span>
          <button
            onClick={() => bulkTraducido.mutate({ ids: selected, traducido: true })}
            className="btn-secondary flex items-center gap-2"
            disabled={bulkTraducido.isPending}
            title={t('Añadir al listado de canales ya traducidos: sus noticias no se procesan')}
          >
            <Languages className="h-4 w-4" />
            {t('Marcar como ya traducidos')}
          </button>
          <button
            onClick={() => bulkTraducido.mutate({ ids: selected, traducido: false })}
            className="btn-secondary"
            disabled={bulkTraducido.isPending}
            title={t('Quitar del listado de canales ya traducidos: volverán a traducirse')}
          >
            {t('Quitar del listado')}
          </button>
          <button onClick={() => setSelected([])} className="text-rss-text-secondary hover:text-rss-text-primary underline">
            {t('Cancelar')}
          </button>
          <button
            onClick={() => {
              if (
                confirm(
                  t('¿Eliminar {{count}} fuentes seleccionadas y todas sus noticias?', { count: selected.length })
                )
              ) {
                bulkDelete.mutate({ ids: selected })
              }
            }}
            className="btn-secondary flex items-center gap-2 text-rss-red"
            disabled={bulkDelete.isPending}
            title={t('Elimina las fuentes seleccionadas y sus noticias (con traducciones, tags y embeddings)')}
          >
            <Trash2 className="h-4 w-4" />
            {t('Eliminar seleccionadas')}
          </button>
        </div>
      )}

      {busqueda.trim() !== '' && (
        <div className="panel flex flex-wrap items-center gap-3 text-sm">
          <span className="text-rss-text-primary">
            {t('{{count}} fuentes coinciden con «{{q}}»', { count: feedsData?.total || 0, q: busqueda })}
          </span>
          <button
            onClick={() => {
              if (
                confirm(
                  t('¿Eliminar TODAS las fuentes que coinciden con «{{q}}» y sus noticias?', { q: busqueda })
                )
              ) {
                bulkDelete.mutate({ q: busqueda.trim() })
              }
            }}
            className="btn-secondary flex items-center gap-2 text-rss-red"
            disabled={bulkDelete.isPending}
            title={t('Borra todas las fuentes que casan con la búsqueda, no solo las de esta página')}
          >
            <Trash2 className="h-4 w-4" />
            {t('Eliminar todas las que coinciden')}
          </button>
        </div>
      )}

      {isLoading ? (
        <div className="flex justify-center py-12">
          <div className="animate-spin rounded-full h-12 w-12 border-b-2 border-primary-50"></div>
        </div>
      ) : (
        <div className="panel overflow-x-auto">
          <table className="w-full">
            <thead className="border-b border-rss-border">
              <tr>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary">
                  <button
                    onClick={() => {
                      const ids = (feedsData?.feeds || []).map((f) => f.id)
                      setSelected(selected.length === ids.length ? [] : ids)
                    }}
                    title={t('Seleccionar todo')}
                    className="text-rss-text-secondary hover:text-rss-text-primary"
                  >
                    {selected.length > 0 &&
                    selected.length === (feedsData?.feeds || []).length ? (
                      <CheckSquare className="h-4 w-4" />
                    ) : (
                      <Square className="h-4 w-4" />
                    )}
                  </button>
                </th>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary">{t('Fuente')}</th>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary">{t('Categoría')} · {t('País')} · {t('Idioma')}</th>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary">{t('Estado')}</th>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary" title={t('Marcar como canal ya en español (no se procesa)')}>
                  {t('Traducido')}
                </th>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary">{t('Noticias')}</th>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary">{t('Última lectura')} / {t('Errores')}</th>
                <th className="px-4 py-3 text-left text-xs font-mono uppercase text-rss-text-secondary">{t('Acciones')}</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-rss-border">
              {feedsData?.feeds?.map((feed) => (
                <tr key={feed.id} className="hover:bg-rss-bg-secondary/60 align-top">
                  <td className="px-4 py-3">
                    <button
                      onClick={() => toggleSelected(feed.id)}
                      className="text-rss-text-secondary hover:text-rss-text-primary"
                      title={t('Seleccionar')}
                    >
                      {selected.includes(feed.id) ? (
                        <CheckSquare className="h-4 w-4" />
                      ) : (
                        <Square className="h-4 w-4" />
                      )}
                    </button>
                  </td>
                  <td className="px-4 py-3">
                    <div className="flex items-start gap-3">
                      <SourceIcon url={feed.url} name={feed.nombre} />
                      <div className="min-w-0">
                        <a
                          href={feed.url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="font-medium text-rss-text-primary hover:text-rss-green-phosphor inline-flex items-center gap-1"
                          title={t('Ver feed')}
                        >
                          <span className="truncate max-w-[22rem]">{feed.nombre}</span>
                          <ExternalLink className="h-3 w-3 shrink-0" />
                        </a>
                        <p className="text-[11px] font-mono text-rss-text-secondary truncate">{feedHost(feed.url)}</p>
                        <p className="text-xs text-rss-text-secondary truncate max-w-xs">
                          {feed.descripcion || t('Sin descripción')}
                        </p>
                      </div>
                    </div>
                  </td>
                  <td className="px-4 py-3 text-sm text-rss-text-secondary">
                    <div className="space-y-0.5">
                      <p>{feed.categoria || '—'}</p>
                      <p>
                        {flagEmoji(feed.pais_iso2)} {feed.pais || '—'}
                      </p>
                      <p className="font-mono text-xs uppercase">{feed.idioma || '—'}</p>
                    </div>
                  </td>
                  <td className="px-4 py-3">
                    <span className={`text-xs px-2 py-1 rounded ${feed.activo ? 'bg-rss-green-dim text-rss-green-phosphor' : 'bg-rss-bg-secondary text-rss-text-secondary'}`}>
                      {feed.activo ? t('Activa') : t('Inactiva')}
                    </span>
                  </td>
                  <td className="px-4 py-3">
                    <button
                      onClick={() =>
                        setFeedTraducido.mutate({ id: feed.id, traducido: !feed.traducido })
                      }
                      className={`text-xs px-2 py-1 rounded ${
                        feed.traducido
                          ? 'bg-green-100 text-green-700'
                          : 'bg-rss-bg-secondary text-rss-text-secondary hover:text-rss-text-primary'
                      }`}
                      title={
                        feed.traducido
                          ? t('Ya en español: sus noticias no se traducen. Pulsa para volver a traducirlas.')
                          : t('Marcar como canal ya en español (no se procesa)')
                      }
                      disabled={setFeedTraducido.isPending}
                    >
                      {feed.traducido ? t('Traducido') : t('Traducir')}
                    </button>
                  </td>
                  <td className="px-4 py-3 text-sm text-rss-text-primary font-mono">{feed.noticias_count || 0}</td>
                  <td className="px-4 py-3 text-xs text-rss-text-secondary">
                    <p>
                      {feed.last_fetched
                        ? new Intl.DateTimeFormat(locale, { year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' }).format(new Date(feed.last_fetched))
                        : '—'}
                    </p>
                    {feed.fallos && feed.fallos > 0 ? (
                      <span className="text-rss-red font-mono" title={feed.last_error || ''}>
                        {feed.fallos} {t('Errores')}
                      </span>
                    ) : (
                      <span className="text-rss-text-secondary">0 {t('Errores')}</span>
                    )}
                  </td>
                  <td className="px-4 py-3">
                    <div className="flex gap-2">
                      <a
                        href={feed.url}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="p-1 rounded text-rss-text-secondary hover:text-rss-green-phosphor"
                        title={t('Ver feed')}
                      >
                        <ExternalLink className="h-4 w-4" />
                      </a>
                      {feed.fallos && feed.fallos > 0 && (
                        <button
                          onClick={() => reactivateFeed.mutate(feed.id)}
                          className="p-1 rounded text-rss-amber hover:text-rss-amber"
                          title={t('Reactivar ({{count}} errores)', { count: feed.fallos })}
                          disabled={reactivateFeed.isPending}
                        >
                          <AlertCircle className="h-4 w-4" />
                        </button>
                      )}
                      <button
                        onClick={() => toggleFeed.mutate(feed.id)}
                        className={`p-1 rounded ${feed.activo ? 'text-rss-text-secondary hover:text-rss-red' : 'text-rss-green-phosphor hover:text-rss-green-dim'}`}
                        title={feed.activo ? t('Desactivar') : t('Activar')}
                      >
                        {feed.activo ? <PowerOff className="h-4 w-4" /> : <Power className="h-4 w-4" />}
                      </button>
                      <button
                        onClick={() => {
                          if (confirm(t('Eliminar esta fuente y todas sus noticias?'))) {
                            deleteFeed.mutate(feed.id)
                          }
                        }}
                        className="p-1 text-rss-text-secondary hover:text-rss-red"
                        title={t('Eliminar')}
                      >
                        <Trash2 className="h-4 w-4" />
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {!isLoading && feedsData && feedsData.total_pages > 1 && (
        <div className="flex flex-col sm:flex-row items-center justify-between gap-4 text-sm bg-rss-bg-secondary p-4 rounded-lg border border-rss-border">
          <div className="text-rss-text-secondary">
            {t('Página {{page}} de {{pages}}', { page, pages: feedsData.total_pages })}
          </div>
          <div className="flex gap-2">
            <button
              onClick={() => setPage(p => Math.max(1, p - 1))}
              disabled={page <= 1}
              className="btn-secondary disabled:opacity-50"
            >
              {t('Anterior')}
            </button>
            <button
              onClick={() => setPage(p => Math.min(feedsData.total_pages, p + 1))}
              disabled={page >= feedsData.total_pages}
              className="btn-secondary disabled:opacity-50"
            >
              {t('Siguiente')}
            </button>
          </div>
        </div>
      )}
    </div>
  )
}
