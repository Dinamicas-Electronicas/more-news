// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState, useEffect, useRef } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../services/api'
import { WikiTooltip } from '../components/ui/WikiTooltip'
import { SourceBadge } from '../components/ui/SourceBadge'
import { SaveSearchModal } from '../components/SaveSearchModal'
import { EntityGraph } from '../components/ui/EntityGraph'
import { useApiSavedSearches } from '../hooks/useApiFavorites'
import { Bookmark, Network, ChevronDown, ChevronUp } from 'lucide-react'
import { useI18n } from '../i18n/I18nContext'

interface Entity {
  valor: string
  tipo: string
  count: number
  wiki_summary?: string
  wiki_url?: string
  image_path?: string
  last_date?: string
}

interface Category {
  id: number
  nombre: string
}

interface Country {
  id: number
  nombre: string
}

interface ConfigModal {
  entity: Entity
}

const TIPOS = [
  { value: 'persona', label: '👤 Persona', color: 'bg-blue-900/30 text-blue-400 border border-blue-500/30' },
  { value: 'organizacion', label: '🏢 Organización', color: 'bg-purple-900/30 text-purple-400 border border-purple-500/30' },
  { value: 'lugar', label: '📍 Lugar', color: 'bg-green-900/30 text-green-400 border border-green-500/30' },
  { value: 'tema', label: '📰 Tema', color: 'bg-amber-900/30 text-amber-400 border border-amber-500/30' },
]

const TIMELINE_WINDOWS: { key: string; label: string; title: string; days: number }[] = [
  { key: '1', label: '24h', title: 'últimas 24 horas', days: 1 },
  { key: '2', label: '2d', title: 'últimos 2 días', days: 2 },
  { key: '3', label: '3d', title: 'últimos 3 días', days: 3 },
  { key: '7', label: '7d', title: 'últimos 7 días', days: 7 },
]

function getTipoInfo(tipo: string) {
  return TIPOS.find(t => t.value === tipo) || TIPOS[3]
}

export function Populares() {
  const { t, formatNumber, formatDate } = useI18n()
  const [entities, setEntities] = useState<Entity[]>([])
  const [categories, setCategories] = useState<Category[]>([])
  const [countries, setCountries] = useState<Country[]>([])
  const [tipo, setTipo] = useState('persona')
  const [countryId, setCountryId] = useState('')
  const [categoryId, setCategoryId] = useState('')
  const [searchQuery, setSearchQuery] = useState('')
  const [sortBy, setSortBy] = useState('count')
  const [activeSearch, setActiveSearch] = useState('')
  const [page, setPage] = useState(1)
  const [totalPages, setTotalPages] = useState(1)
  const [loading, setLoading] = useState(false)
  const [configModal, setConfigModal] = useState<ConfigModal | null>(null)
  const [saving, setSaving] = useState(false)
  const [successMsg, setSuccessMsg] = useState('')
  const [expandedEntities, setExpandedEntities] = useState<Set<string>>(new Set())
  const [allExpanded, setAllExpanded] = useState(false)

  const [newsModal, setNewsModal] = useState<Entity | null>(null)
  const [newsModalMode, setNewsModalMode] = useState<'news' | 'timeline'>('news')
  const [timelineLabel, setTimelineLabel] = useState('últimas 24 horas')
  const [entityNews, setEntityNews] = useState<any[]>([])
  const [newsLoading, setNewsLoading] = useState(false)
  const [newsTotal, setNewsTotal] = useState(0)
  const [newsError, setNewsError] = useState<string | null>(null)
  const newsAbortRef = useRef<AbortController | null>(null)

  const [newTipo, setNewTipo] = useState('')
  const [aliasInput, setAliasInput] = useState('')
  const [canonicalInput, setCanonicalInput] = useState('')
  const [viewMode, setViewMode] = useState<'list' | 'network'>('list')
  const [activeTab, setActiveTab] = useState<'tipo' | 'alias'>('tipo')

  const fileInputRef = useRef<HTMLInputElement>(null)
  const [showSaveModal, setShowSaveModal] = useState(false)
  const { createSearch } = useApiSavedSearches()

  const hasEntityFilters = !!(countryId || categoryId || activeSearch)

  useEffect(() => {
    api.get('/categories').then(res => setCategories(res.data)).catch(console.error)
    api.get('/countries').then(res => setCountries(res.data)).catch(console.error)
  }, [])

  useEffect(() => {
    setPage(1)
  }, [tipo, countryId, categoryId, activeSearch, sortBy])

  useEffect(() => {
    fetchEntities()
  }, [tipo, countryId, categoryId, activeSearch, page, sortBy])

  const fetchEntities = async () => {
    setLoading(true)
    try {
      const params = new URLSearchParams()
      params.append('tipo', tipo)
      if (countryId) params.append('country_id', countryId)
      if (categoryId) params.append('category_id', categoryId)
      if (activeSearch) params.append('q', activeSearch)
      params.append('sort_by', sortBy)
      params.append('page', page.toString())
      params.append('per_page', '50')
      const res = await api.get(`/entities?${params}`)
      setEntities(res.data.entities || [])
      setTotalPages(res.data.total_pages || 1)
    } catch (err) {
      console.error(err)
    } finally {
      setLoading(false)
    }
  }

  const openConfig = (entity: Entity) => {
    setConfigModal({ entity })
    setNewTipo(entity.tipo)
    setAliasInput(entity.valor)
    setCanonicalInput(entity.valor)
    setActiveTab('tipo')
    setSuccessMsg('')
  }

  const closeConfig = () => {
    setConfigModal(null)
    setSaving(false)
    setSuccessMsg('')
  }

  const openNews = async (entity: Entity) => {
    // Cancel any pending request
    if (newsAbortRef.current) {
      newsAbortRef.current.abort()
    }
    newsAbortRef.current = new AbortController()
    
    setNewsModalMode('news')
    setNewsModal(entity)
    setNewsLoading(true)
    setEntityNews([])
    setNewsTotal(0)
    setNewsError(null)
    
    const timeout = setTimeout(() => {
      if (newsAbortRef.current) {
        newsAbortRef.current.abort()
        setNewsError(t('Se agotó el tiempo de espera. Esta entidad puede tener demasiados datos.'))
        setNewsLoading(false)
      }
    }, 60000)
    
    try {
      const params = new URLSearchParams()
      params.append('valor', entity.valor)
      params.append('tipo', entity.tipo)
      params.append('per_page', '30')
      const res = await api.get(`/entities/news?${params}`, { signal: newsAbortRef.current.signal })
      clearTimeout(timeout)
      setEntityNews(res.data.news || [])
      setNewsTotal(res.data.total || 0)
    } catch (err: any) {
      clearTimeout(timeout)
      if (err.name === 'AbortError' || err.name === 'CanceledError') {
        return
      }
      console.error(err)
      setNewsError(t('No se pudieron cargar las noticias. Inténtalo de nuevo.'))
    } finally {
      setNewsLoading(false)
    }
  }

  const openTimeline = async (entity: Entity, win: typeof TIMELINE_WINDOWS[number]) => {
    // Cancel any pending request
    if (newsAbortRef.current) {
      newsAbortRef.current.abort()
    }
    newsAbortRef.current = new AbortController()
    
    setTimelineLabel(win.title)
    setNewsModalMode('timeline')
    setNewsModal(entity)
    setNewsLoading(true)
    setEntityNews([])
    setNewsTotal(0)
    setNewsError(null)
    
    const timeout = setTimeout(() => {
      if (newsAbortRef.current) {
        newsAbortRef.current.abort()
        setNewsError(t('Se agotó el tiempo de espera. Esta entidad puede tener demasiados datos.'))
        setNewsLoading(false)
      }
    }, 60000)
    
    try {
      const params = new URLSearchParams()
      params.append('valor', entity.valor)
      params.append('tipo', entity.tipo)
      params.append('days', String(win.days))
      params.append('per_page', '50')
      const res = await api.get(`/entities/news?${params}`, { signal: newsAbortRef.current.signal })
      clearTimeout(timeout)
      setEntityNews(res.data.news || [])
      setNewsTotal(res.data.total || 0)
    } catch (err: any) {
      clearTimeout(timeout)
      if (err.name === 'AbortError' || err.name === 'CanceledError') {
        return
      }
      console.error(err)
      setNewsError(t('No se pudieron cargar las noticias. Inténtalo de nuevo.'))
    } finally {
      setNewsLoading(false)
    }
  }

  const handleSaveTipo = async () => {
    if (!configModal || newTipo === configModal.entity.tipo) return
    setSaving(true)
    try {
      await api.post('/admin/entities/retype', {
        valor: configModal.entity.valor,
        new_tipo: newTipo,
      })
      setSuccessMsg(t('✅ Tipo cambiado a «{{tipo}}»', { tipo: t(getTipoInfo(newTipo).label) }))
      setConfigModal(null)
      fetchEntities()
    } catch (err: any) {
      setSuccessMsg(t('❌ Error: {{error}}', { error: err?.response?.data?.error || t('Error desconocido') }))
    } finally {
      setSaving(false)
    }
  }

  const handleSaveAlias = async () => {
    if (!canonicalInput.trim() || !aliasInput.trim()) return
    setSaving(true)
    const aliasesList = aliasInput.split(/[\n,]+/).map(a => a.trim()).filter(a => a.length > 0)
    if (aliasesList.length === 0) {
      setSaving(false)
      return
    }
    try {
      await api.post('/admin/aliases', {
        aliases: aliasesList,
        canonical_name: canonicalInput.trim(),
        tipo: configModal?.entity.tipo || newTipo,
      })
      setSuccessMsg(t('✅ {{count}} alias creados y fusionados en «{{name}}»', {
        count: formatNumber(aliasesList.length),
        name: canonicalInput,
      }))
      setAliasInput('')
      fetchEntities()
    } catch (err: any) {
      setSuccessMsg(t('❌ Error: {{error}}', { error: err?.response?.data?.error || t('El alias ya existe') }))
    } finally {
      setSaving(false)
    }
  }

  const handleExportAliases = async () => {
    try {
      const res = await api.get('/admin/aliases/export', { responseType: 'blob' })
      const url = window.URL.createObjectURL(new Blob([res.data]))
      const link = document.createElement('a')
      link.href = url
      link.setAttribute('download', 'aliases.csv')
      document.body.appendChild(link)
      link.click()
      link.remove()
    } catch (err) { console.error(err) }
  }

  const handleImportAliases = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    if (!file) return
    const formData = new FormData()
    formData.append('file', file)
    try {
      const res = await api.post('/admin/aliases/import', formData, { headers: { 'Content-Type': 'multipart/form-data' } })
      alert(t('✅ Importados: {{inserted}}, omitidos: {{skipped}}', {
        inserted: formatNumber(res.data.inserted),
        skipped: formatNumber(res.data.skipped),
      }))
      e.target.value = ''
    } catch { alert(t('❌ Error al importar el CSV')) }
  }

  const handleBackupDB = async () => {
    try {
      const res = await api.get('/admin/backup', { responseType: 'blob' })
      const url = window.URL.createObjectURL(new Blob([res.data]))
      const link = document.createElement('a')
      link.href = url
      const now = new Date().toISOString().slice(0, 19).replace(/[T:]/g, '-')
      link.setAttribute('download', `backup_${now}.sql`)
      document.body.appendChild(link)
      link.click()
      link.remove()
    } catch (err: any) {
      alert(t('❌ Error al generar la copia de seguridad. Comprueba que pg_dump esté disponible.'))
    }
  }

  const selectedCountry = countries.find(c => c.id.toString() === countryId)

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-rss-text-primary">{t('Red de entidades')}</h1>
          <p className="text-sm text-rss-text-secondary mt-1">{t('Explora entidades, personas, lugares y organizaciones')}</p>
        </div>
      </div>

      {/* View Tabs */}
      <div className="flex gap-2 border-b border-gray-700 pb-2">
        <button
          onClick={() => setViewMode('list')}
          className={`px-4 py-2 text-sm font-medium rounded-t transition-colors ${
            viewMode === 'list' 
              ? 'bg-rss-green-dim/20 text-rss-green-phosphor border-b-2 border-rss-green-phosphor' 
              : 'text-rss-text-secondary hover:text-rss-text-primary'
          }`}
        >
          📋 {t('Vista de lista')}
        </button>
        <button
          onClick={() => setViewMode('network')}
          className={`px-4 py-2 text-sm font-medium rounded-t transition-colors ${
            viewMode === 'network' 
              ? 'bg-rss-green-dim/20 text-rss-green-phosphor border-b-2 border-rss-green-phosphor' 
              : 'text-rss-text-secondary hover:text-rss-text-primary'
          }`}
        >
          🔗 {t('Grafo de red')}
        </button>
      </div>

      {/* Network Graph View */}
      {viewMode === 'network' && (
        <EntityGraph />
      )}

      {/* List View */}
      {viewMode === 'list' && (
      <>
      {/* Header Actions */}
      <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-3">
        <div className="flex gap-2">
          <button
            onClick={() => setAllExpanded(p => !p)}
            className="px-3 py-1.5 text-sm border border-gray-700 rounded hover:bg-gray-800 transition-colors"
          >
            {allExpanded ? <><ChevronUp className="w-4 h-4 inline" /> {t('Contraer todo')}</> : <><ChevronDown className="w-4 h-4 inline" /> {t('Expandir todo')}</>}
          </button>
        </div>
        <div className="flex flex-wrap gap-2">
          <button onClick={handleExportAliases} className="px-3 py-1.5 text-sm border border-gray-700 rounded hover:bg-gray-800">
            📤 {t('Exportar alias')}
          </button>
          <label className="px-3 py-1.5 text-sm border border-gray-700 rounded hover:bg-gray-800 cursor-pointer">
            📥 {t('Importar alias')}
            <input ref={fileInputRef} type="file" accept=".csv" onChange={handleImportAliases} className="hidden" />
          </label>
          <button onClick={handleBackupDB} className="px-3 py-1.5 text-sm bg-amber-600 hover:bg-amber-500 text-white rounded font-medium">
            💾 {t('Copia de la base de datos')}
          </button>
          {hasEntityFilters && (
            <button onClick={() => setShowSaveModal(true)} className="px-3 py-1.5 text-sm border border-gray-700 rounded hover:bg-gray-800">
              <Bookmark className="h-4 w-4 inline mr-1" /> {t('Guardar')}
            </button>
          )}
        </div>
      </div>

      {/* Filters */}
      <div className="panel">
        <div className="grid grid-cols-1 md:grid-cols-5 gap-4">
          <div>
            <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">{t('Tipo')}</label>
            <select value={tipo} onChange={(e) => setTipo(e.target.value)} className="input">
              {TIPOS.map(item => (
                <option key={item.value} value={item.value}>{t(item.label)}</option>
              ))}
            </select>
          </div>
          <div>
            <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">{t('País')}</label>
            <select value={countryId} onChange={(e) => setCountryId(e.target.value)} className="input">
              <option value="">🌍 {t('Global')}</option>
              {countries.map(c => (
                <option key={c.id} value={c.id}>{c.nombre}</option>
              ))}
            </select>
          </div>
          <div>
            <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">{t('Categoría')}</label>
            <select value={categoryId} onChange={(e) => setCategoryId(e.target.value)} className="input">
              <option value="">{t('Todas las categorías')}</option>
              {categories.map(c => (
                <option key={c.id} value={c.id}>{c.nombre}</option>
              ))}
            </select>
          </div>
          <div>
            <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">{t('Ordenar por')}</label>
            <select value={sortBy} onChange={(e) => setSortBy(e.target.value)} className="input">
              <option value="count">{t('Más menciones')}</option>
              <option value="name">{t('Nombre A-Z')}</option>
              <option value="recent">{t('Más recientes')}</option>
            </select>
          </div>
          <div>
            <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">{t('Buscar')}</label>
            <div className="flex gap-2">
              <input
                type="text"
                value={searchQuery}
                onChange={e => setSearchQuery(e.target.value)}
                onKeyDown={e => e.key === 'Enter' && setActiveSearch(searchQuery)}
                placeholder={t('Término o alias...')}
                className="input flex-1"
              />
              <button
                onClick={() => setActiveSearch(searchQuery)}
                className="btn-secondary px-3"
              >
                🔍
              </button>
            </div>
          </div>
        </div>
      </div>

      {/* Entity List */}
      {loading ? (
        <div className="panel p-16 flex justify-center">
          <div className="animate-spin rounded-full h-10 w-10 border-b-2 border-primary-50" />
        </div>
      ) : entities.length === 0 ? (
        <div className="panel p-16 text-center text-rss-text-secondary">
          <Network className="w-12 h-12 mx-auto mb-4 text-gray-600" />
          {t('No se encontraron entidades')}
        </div>
      ) : (
        <div className="panel overflow-hidden">
          <div className="p-4 border-b border-gray-700">
            <div className="flex items-center justify-between">
              <span className="text-sm text-rss-text-secondary font-mono">{t('{{count}} entidades', { count: formatNumber(entities.length) })}</span>
            </div>
          </div>
          <div className="p-4 space-y-2">
            {entities.map((entity) => {
              const isExpanded = allExpanded || expandedEntities.has(entity.valor)
              const tipoInfo = getTipoInfo(entity.tipo)
              return (
                <div key={entity.valor} className={`rounded-lg ${isExpanded ? 'bg-gray-800/50' : ''} transition-colors`}>
                  <div 
                    className="flex items-center justify-between px-2 py-2 cursor-pointer hover:bg-gray-800 transition-colors"
                    onClick={() => setExpandedEntities(prev => {
                      const next = new Set(prev)
                      if (next.has(entity.valor)) next.delete(entity.valor)
                      else next.add(entity.valor)
                      return next
                    })}
                  >
                    <div className="flex items-center gap-3 min-w-0">
                      {entity.image_path && (
                        <img src={entity.image_path} alt={entity.valor} className="w-20 h-20 object-cover rounded-xl shrink-0 bg-gray-800 border border-gray-700" onError={(e) => e.currentTarget.style.display = 'none'} />
                      )}
                      <div className="min-w-0">
                        <div className="flex items-center gap-2">
                          <WikiTooltip name={entity.valor} summary={entity.wiki_summary} imagePath={entity.image_path} wikiUrl={entity.wiki_url}>
                            <span className="font-semibold text-lg text-primary-50 hover:text-primary-300 transition-colors">{entity.valor}</span>
                          </WikiTooltip>
                          <span className="text-sm text-rss-text-secondary shrink-0 font-mono">#{formatNumber(entity.count)}</span>
                        </div>
                        {entity.wiki_summary && (
                          <p className="text-sm text-rss-text-secondary mt-1 line-clamp-2 leading-relaxed">{entity.wiki_summary}</p>
                        )}
                      </div>
                    </div>
                    <div className="flex items-center gap-2">
                      <span className={`inline-flex items-center px-3 py-1 rounded-lg text-sm font-semibold ${tipoInfo.color}`}>
                        {t(tipoInfo.label)}
                      </span>
                      <span className="text-rss-text-secondary">{formatNumber(entity.count)}</span>
                    </div>
                  </div>
                  {isExpanded && (
                    <div className="p-3 pt-0">
                      <div className="flex items-center gap-2 mb-2">
                        <button onClick={() => openNews(entity)} className="px-2 py-1 text-xs rounded border border-gray-700 hover:bg-gray-800 transition-colors">
                          🔍 {t('Ver noticias')}
                        </button>
                        <button onClick={() => openConfig(entity)} className="px-2 py-1 text-xs rounded border border-gray-700 hover:bg-gray-800 transition-colors">
                          ⚙️ {t('Configurar')}
                        </button>
                      </div>
                      <div className="flex flex-wrap gap-1">
                        {TIMELINE_WINDOWS.map((win) => (
                          <button key={win.key} onClick={() => openTimeline(entity, win)} className="inline-flex items-center px-2 py-0.5 text-xs rounded bg-primary-900/30 text-primary-50 hover:bg-primary-900/50 border border-primary-500/30 transition-colors" title={t(win.title)}>
                            {win.label}
                          </button>
                        ))}
                      </div>
                    </div>
                  )}
                </div>
              )
            })}
          </div>
        </div>
      )}

      {/* Pagination */}
      {!loading && entities.length > 0 && totalPages > 1 && (
        <div className="flex items-center justify-between gap-4 bg-gray-900 p-4 rounded-lg border border-gray-700">
          <div className="text-rss-text-secondary text-sm">
            {t('Página')} <span className="font-semibold text-rss-text-primary">{formatNumber(page)}</span> {t('de')} <span className="font-semibold text-rss-text-primary">{formatNumber(totalPages)}</span>
          </div>
          <div className="flex gap-2">
            <button onClick={() => setPage(p => Math.max(1, p - 1))} disabled={page <= 1} className="btn-secondary disabled:opacity-50">{t('Anterior')}</button>
            <button onClick={() => setPage(p => Math.min(totalPages, p + 1))} disabled={page >= totalPages} className="btn-secondary disabled:opacity-50">{t('Siguiente')}</button>
          </div>
        </div>
      )}

      {/* Configure Modal */}
      {configModal && (
        <div className="fixed inset-0 bg-black/60 flex items-center justify-center z-50 p-4" onClick={closeConfig}>
          <div className="bg-gray-900 rounded-xl shadow-2xl w-full max-w-md border border-gray-700" onClick={e => e.stopPropagation()}>
            <div className="flex items-center gap-4 px-6 py-4 border-b border-gray-700">
              {configModal.entity.image_path && (
                <img src={configModal.entity.image_path} alt={configModal.entity.valor} className="w-24 h-24 object-cover rounded-xl border-2 border-gray-600" />
              )}
              <div>
                <h2 className="text-xl font-bold text-gray-50">{configModal.entity.valor}</h2>
                <p className="text-sm text-gray-400 mt-1">{t('Configurar entidad')}</p>
              </div>
              <button onClick={closeConfig} className="text-gray-400 hover:text-gray-200 text-xl leading-none">✕</button>
            </div>
            <div className="flex border-b border-gray-700">
              <button onClick={() => { setActiveTab('tipo'); setSuccessMsg('') }} className={`flex-1 py-3 text-sm font-medium transition-colors ${activeTab === 'tipo' ? 'border-b-2 border-primary-50 text-primary-50' : 'text-gray-400 hover:text-gray-200'}`}>
                🔄 {t('Cambiar tipo')}
              </button>
              <button onClick={() => { setActiveTab('alias'); setSuccessMsg('') }} className={`flex-1 py-3 text-sm font-medium transition-colors ${activeTab === 'alias' ? 'border-b-2 border-primary-50 text-primary-50' : 'text-gray-400 hover:text-gray-200'}`}>
                🔁 {t('Crear alias')}
              </button>
            </div>
            <div className="p-6">
              {activeTab === 'tipo' && (
                <div>
                  <p className="text-sm text-gray-400 mb-4">
                    {t('Mueve «{{name}}» a otra categoría. Afecta a todas las etiquetas con este valor en la base de datos.', { name: configModal.entity.valor })}
                  </p>
                  <div className="grid grid-cols-2 gap-2 mb-4">
                    {TIPOS.map(item => (
                      <button key={item.value} onClick={() => setNewTipo(item.value)} className={`px-4 py-3 rounded-xl border-2 text-base font-semibold transition-all ${newTipo === item.value ? 'border-primary-50 bg-primary-900/30 text-primary-50' : 'border-gray-700 hover:border-gray-600'}`}>
                        {t(item.label)}
                        {item.value === configModal.entity.tipo && <span className="ml-1 text-xs text-gray-500">{t('(actual)')}</span>}
                      </button>
                    ))}
                  </div>
                  {successMsg && <p className="text-sm mb-3 py-2 px-3 rounded bg-gray-800">{successMsg}</p>}
                  <button onClick={handleSaveTipo} disabled={saving || newTipo === configModal.entity.tipo} className="w-full py-2 bg-primary-600 hover:bg-primary-500 disabled:opacity-50 disabled:cursor-not-allowed text-white rounded-lg font-medium text-sm transition-colors">
                    {saving ? t('Guardando...') : t('Cambiar tipo')}
                  </button>
                </div>
              )}
              {activeTab === 'alias' && (
                <div>
                  <p className="text-sm text-gray-400 mb-4">
                    {t('Crea un alias para normalizar variantes del nombre. El alias se asignará al nombre canónico que definas.')}
                  </p>
                  <div className="mb-3">
                    <label className="block text-sm font-medium mb-1">{t('Alias')} <span className="text-gray-500 font-normal">{t('(separados por comas o saltos de línea)')}</span></label>
                    <textarea value={aliasInput} onChange={e => setAliasInput(e.target.value)} className="input min-h-[80px] resize-y" placeholder={t('p. ej.: donald trump, el presidente\ntrump')} />
                  </div>
                  <div className="mb-4">
                    <label className="block text-sm font-medium mb-1">{t('Nombre canónico')} <span className="text-gray-500 font-normal">{t('(nombre normalizado correcto)')}</span></label>
                    <input type="text" value={canonicalInput} onChange={e => setCanonicalInput(e.target.value)} className="input" placeholder={t('p. ej.: Donald Trump')} />
                  </div>
                  {successMsg && <p className="text-sm mb-3 py-2 px-3 rounded bg-gray-800">{successMsg}</p>}
                  <button onClick={handleSaveAlias} disabled={saving || !aliasInput.trim() || !canonicalInput.trim()} className="w-full py-2 bg-green-600 hover:bg-green-500 disabled:opacity-50 disabled:cursor-not-allowed text-white rounded-lg font-medium text-sm transition-colors">
                    {saving ? t('Creando...') : t('Crear alias')}
                  </button>
                </div>
              )}
            </div>
          </div>
        </div>
      )}

      </>
      )}

      {/* News Modal */}
      {newsModal && (
        <div className="fixed inset-0 bg-black/60 flex items-center justify-center z-50 p-4" onClick={() => setNewsModal(null)}>
          <div className="bg-gray-900 rounded-xl shadow-2xl w-full max-w-2xl max-h-[85vh] overflow-hidden flex flex-col border border-gray-700" onClick={e => e.stopPropagation()}>
            <div className="flex items-center justify-between px-6 py-4 border-b border-gray-700">
              <div>
                <h2 className="text-lg font-bold text-gray-50">
                  {newsModalMode === 'timeline' ? <>📈 {t('Cronología de «{{valor}}»', { valor: newsModal.valor })}</> : <>{t('Noticias sobre «{{valor}}»', { valor: newsModal.valor })}</>}
                </h2>
                <p className="text-sm text-gray-400 mt-0.5">
                  {newsModalMode === 'timeline'
                    ? t('Últimas {{count}} noticias · {{window}} ({{tipo}})', {
                        count: formatNumber(Math.min(entityNews.length, 50)),
                        window: t(timelineLabel),
                        tipo: t(getTipoInfo(newsModal.tipo).label),
                      })
                    : t('{{count}} noticias encontradas ({{tipo}})', {
                        count: formatNumber(newsTotal),
                        tipo: t(getTipoInfo(newsModal.tipo).label),
                      })}
                </p>
              </div>
              <button onClick={() => setNewsModal(null)} className="text-gray-400 hover:text-gray-200 text-xl leading-none">✕</button>
            </div>
            <div className="p-4 overflow-y-auto">
              {newsError ? (
                <div className="text-center py-10">
                  <p className="text-rss-red mb-3">{newsError}</p>
                  <button 
                    onClick={() => newsModal && openNews(newsModal)} 
                    className="btn-secondary text-sm"
                  >
                    {t('Reintentar')}
                  </button>
                </div>
              ) : newsLoading ? (
                <div className="text-center py-10 flex flex-col items-center">
                  <div className="w-8 h-8 border-2 border-gray-700 border-t-primary-50 rounded-full animate-spin mb-3" />
                  <span className="text-gray-400">{t('Cargando noticias...')}</span>
                </div>
              ) : entityNews.length === 0 ? (
                <div className="text-center py-10 text-gray-400">
                  {newsModalMode === 'timeline' ? t('No hay noticias de esta entidad en {{window}}.', { window: t(timelineLabel) }) : t('Ninguna noticia menciona esta entidad.')}
                </div>
              ) : newsModalMode === 'timeline' ? (
                <ol className="relative border-l-2 border-primary-500/30 ml-2 space-y-4">
                  {entityNews.map((n) => (
                    <li key={n.id} className="ml-4 relative">
                      <span className="absolute -left-[21px] top-2 h-3 w-3 rounded-full bg-primary-500 ring-2 ring-primary-900" />
                      <div className="flex items-baseline gap-2">
                        {n.fecha && (
                          <span className="text-[11px] font-semibold text-primary-400 shrink-0 tabular-nums">
                            {formatDate(n.fecha, { hour: '2-digit', minute: '2-digit' })}
                          </span>
                        )}
                        {n.fecha && (
                          <span className="text-[10px] text-gray-500 shrink-0 tabular-nums">
                            {formatDate(n.fecha, { day: '2-digit', month: '2-digit', year: '2-digit' })}
                          </span>
                        )}
                      </div>
                      <Link to={`/news/${n.id}`} onClick={() => setNewsModal(null)} className="block p-3 mt-1 rounded-lg hover:bg-gray-800 transition-colors border border-gray-700">
                        <div className="flex items-start gap-3">
                          {n.imagen_url && <img src={n.imagen_url} alt="" className="w-20 h-14 object-cover rounded-md shrink-0" onError={(e) => e.currentTarget.style.display = 'none'} />}
                          <div className="min-w-0">
                            <div className="font-medium text-sm text-gray-50 line-clamp-2">{n.title_translated || n.titulo}</div>
                            <p className="text-xs text-gray-400 mt-1 line-clamp-2">{n.summary_translated || n.resumen}</p>
                            <div className="mt-1 text-[11px] text-gray-400">
                              <SourceBadge news={n} />
                            </div>
                          </div>
                        </div>
                      </Link>
                    </li>
                  ))}
                </ol>
              ) : (
                <ul className="space-y-2">
                  {entityNews.map((n) => (
                    <li key={n.id}>
                      <Link to={`/news/${n.id}`} onClick={() => setNewsModal(null)} className="block p-3 rounded-lg hover:bg-gray-800 transition-colors border border-gray-700">
                        <div className="flex items-start gap-3">
                          {n.imagen_url && <img src={n.imagen_url} alt="" className="w-20 h-14 object-cover rounded-md shrink-0" onError={(e) => e.currentTarget.style.display = 'none'} />}
                          <div className="min-w-0">
                            <div className="font-medium text-sm text-gray-50 line-clamp-2">{n.title_translated || n.titulo}</div>
                            <p className="text-xs text-gray-400 mt-1 line-clamp-2">{n.summary_translated || n.resumen}</p>
                            {n.fecha && <span className="text-[11px] text-gray-500 mt-1 block font-mono">{formatDate(n.fecha)}</span>}
                            <div className="mt-1 text-[11px] text-gray-400">
                              <SourceBadge news={n} />
                            </div>
                          </div>
                        </div>
                      </Link>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          </div>
        </div>
      )}

      <SaveSearchModal
        isOpen={showSaveModal}
        onClose={() => setShowSaveModal(false)}
        onSave={(label) => {
          const params: Record<string, string> = { tipo }
          if (countryId) params.countryId = countryId
          if (categoryId) params.categoryId = categoryId
          if (activeSearch) params.q = activeSearch
          createSearch('entity', label, params)
        }}
        typeLabel={t('búsqueda de {{tipo}}', { tipo: t(getTipoInfo(tipo).label) })}
      />
    </div>
  )
}
