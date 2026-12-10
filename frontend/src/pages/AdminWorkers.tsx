// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { api } from '../services/api'
import { useI18n } from '../i18n/I18nContext'
import {
  Cpu, Play, Square, Settings, RefreshCw, Loader2, Server, Wifi, Plus, Trash2, Key,
  TrendingUp, Activity, HardDrive, Power, RotateCw, Download, Gauge, AlertTriangle,
  CheckCircle2, Minus, Users, Zap,
} from 'lucide-react'

interface WorkerStatus {
  type: string
  workers: number
  status: string
  running: number
  mode?: 'native'
}

interface TranslationStats {
  translations_last_1min: number
  translations_last_5min: number
  rate_per_second: number
  rate_per_minute: number
  active_workers: number
  remote_workers_online: number
}

interface SystemService {
  name: string
  label: string
  status: string
  controllable: boolean
}

interface SystemGPU {
  detected: boolean
  name: string
  driver: string
  memory_mb: number
  compatible: boolean
  reason: string
  pack_installed: boolean
  pack_version: string
  pack_configured: boolean
  /** Orden a ejecutar para activar la GPU (solo edición Linux). */
  install_hint?: string
  pack_status: string
  pack_progress: number
  pack_error: string
}

interface SystemInfo {
  translations: {
    pending: number
    done: number
    error: number
    last_5min: number
    rate_per_min: number
  }
  news: { total: number; feeds: number }
  workers: { type: string; workers: number; status: string; mode: string }
  system: {
    cpu_cores: number
    ram_total_mb: number
    ram_free_mb: number
    disk_total_mb: number
    disk_free_mb: number
  }
  services: SystemService[]
  gpu: SystemGPU
}

interface TranslatorInstance {
  id: string
  state: string
}

interface TranslatorWorkerStat {
  id: string
  state: string
  items_5m: number
  items_10m: number
  rate_per_min: number
  last_seen_s: number
}

interface TranslatorLive {
  mode: 'native'
  pack_ready: boolean
  configured: number
  /** Máximo de instancias que caben en la RAM (0 = sin límite conocido). */
  capacity: number
  instances: TranslatorInstance[]
  workers: TranslatorWorkerStat[]
  queue: number
  done: number
  error: number
  rate_per_min: number
  last_5min: number
}

interface RemoteWorker {
  id: number
  name: string
  api_key?: string
  capabilities: string
  status: string
  last_seen?: string
  created_at: string
}

/** Etiqueta legible (y color) de un estado de servicio/instancia. */
function estadoInfo(state: string, t: (text: string) => string): { label: string; dot: string; text: string; border: string; bg: string } {
  switch (state) {
    case 'running':
      return { label: t('En ejecución'), dot: 'bg-emerald-500', text: 'text-emerald-700', border: 'border-emerald-200', bg: 'bg-emerald-50' }
    case 'starting':
      return { label: t('Arrancando'), dot: 'bg-amber-500 animate-pulse', text: 'text-amber-700', border: 'border-amber-200', bg: 'bg-amber-50' }
    case 'stopping':
      return { label: t('Parando'), dot: 'bg-amber-500 animate-pulse', text: 'text-amber-700', border: 'border-amber-200', bg: 'bg-amber-50' }
    case 'failed':
      return { label: t('Con error'), dot: 'bg-red-500', text: 'text-red-700', border: 'border-red-200', bg: 'bg-red-50' }
    case 'idle':
      return { label: t('Sin trabajo'), dot: 'bg-sky-500', text: 'text-sky-700', border: 'border-sky-200', bg: 'bg-sky-50' }
    case 'stalled':
      return { label: t('Sin reportar'), dot: 'bg-amber-500', text: 'text-amber-700', border: 'border-amber-200', bg: 'bg-amber-50' }
    case 'not_installed':
      return { label: t('Sin instalar'), dot: 'bg-slate-400', text: 'text-slate-600', border: 'border-slate-200', bg: 'bg-slate-100' }
    default:
      return { label: t('Parado'), dot: 'bg-slate-400', text: 'text-slate-600', border: 'border-slate-200', bg: 'bg-slate-100' }
  }
}

function EstadoBadge({ state, size = 'md' }: { state: string; size?: 'md' | 'lg' }) {
  const { t } = useI18n()
  const info = estadoInfo(state, t)
  const base = size === 'lg'
    ? 'gap-2 px-3 py-1.5 text-sm'
    : 'gap-1.5 px-2.5 py-1 text-xs'
  return (
    <span className={`inline-flex items-center rounded-full border font-medium ${base} ${info.bg} ${info.text} ${info.border}`}>
      <span className={`rounded-full ${info.dot} ${size === 'lg' ? 'w-2.5 h-2.5' : 'w-2 h-2'}`} />
      {info.label}
    </span>
  )
}

/** Chispa (sparkline) del ritmo de los últimos muestreos. */
function Sparkline({ points, color = '#72FF8A' }: { points: number[]; color?: string }) {
  const { t } = useI18n()
  if (points.length < 2) {
    return (
      <div className="h-16 flex items-center justify-center text-xs text-rss-text-secondary">
        {t('recopilando…')}
      </div>
    )
  }
  const max = Math.max(...points, 1)
  const step = 100 / (points.length - 1)
  const path = points
    .map((v, i) => `${i === 0 ? 'M' : 'L'}${(i * step).toFixed(2)},${(100 - (v / max) * 92).toFixed(2)}`)
    .join(' ')
  const area = `${path} L100,100 L0,100 Z`
  return (
    <svg viewBox="0 0 100 100" preserveAspectRatio="none" className="w-full h-16">
      <path d={area} fill={color} opacity="0.08" />
      <path d={path} fill="none" stroke={color} strokeWidth="2.5" vectorEffect="non-scaling-stroke" />
    </svg>
  )
}

export function AdminWorkers() {
  const { t, locale, formatNumber } = useI18n()
  const [status, setStatus] = useState<WorkerStatus | null>(null)
  const [tStats, setTStats] = useState<TranslationStats | null>(null)
  const [sys, setSys] = useState<SystemInfo | null>(null)
  const [live, setLive] = useState<TranslatorLive | null>(null)
  const [loading, setLoading] = useState(true)
  const [actionLoading, setActionLoading] = useState<string | null>(null)
  const [configType, setConfigType] = useState<'cpu' | 'gpu'>('cpu')
  const [configWorkers, setConfigWorkers] = useState(1)
  const [mensaje, setMensaje] = useState<{ tipo: 'ok' | 'error'; texto: string } | null>(null)

  const [rateHistory, setRateHistory] = useState<number[]>([])

  const [remoteWorkers, setRemoteWorkers] = useState<RemoteWorker[]>([])
  const [showAddForm, setShowAddForm] = useState(false)
  const [newWorkerName, setNewWorkerName] = useState('')
  const [newWorkerCapabilities, setNewWorkerCapabilities] = useState('cpu')
  const [newWorkerKey, setNewWorkerKey] = useState<string | null>(null)

  const configInit = useRef(false)

  const fmt = (n: number | null | undefined): string => {
    if (n === null || n === undefined || Number.isNaN(n)) return '—'
    return formatNumber(n)
  }

  const gb = (mb: number | undefined): string => {
    if (!mb) return '—'
    return (mb / 1024).toLocaleString(locale, { minimumFractionDigits: 1, maximumFractionDigits: 1 })
  }

  const fetchSystem = useCallback(async () => {
    try {
      const res = await api.get('/admin/system')
      setSys(res.data)
    } catch (err) {
      console.error('Error al pedir el estado del sistema:', err)
    }
  }, [])

  const fetchLive = useCallback(async () => {
    try {
      const res = await api.get('/admin/workers/live')
      const data: TranslatorLive = res.data
      setLive(data)
      setRateHistory((prev) => [...prev.slice(-39), data.rate_per_min || 0])
    } catch (err) {
      console.error('Error al pedir el estado de los traductores:', err)
    }
  }, [])

  const fetchStatus = useCallback(async () => {
    try {
      const res = await api.get('/admin/workers/status')
      setStatus(res.data)
      if (!configInit.current) {
        setConfigType(res.data.type === 'gpu' ? 'gpu' : 'cpu')
        setConfigWorkers(res.data.workers || 1)
        configInit.current = true
      }
      const statsRes = await api.get('/admin/workers/stats')
      setTStats(statsRes.data)
    } catch (err) {
      console.error('Error al pedir el estado:', err)
    }
  }, [])

  const fetchRemoteWorkers = useCallback(async () => {
    try {
      const res = await api.get('/admin/workers/remote')
      setRemoteWorkers(res.data)
    } catch (err) {
      console.error('Error al pedir los traductores remotos:', err)
    }
  }, [])

  useEffect(() => {
    let cancelled = false
    Promise.all([fetchStatus(), fetchLive(), fetchSystem(), fetchRemoteWorkers()])
      .finally(() => { if (!cancelled) setLoading(false) })

    const timerLive = setInterval(() => { fetchLive(); fetchSystem() }, 3000)
    const timerStatus = setInterval(fetchStatus, 15000)
    return () => {
      cancelled = true
      clearInterval(timerLive)
      clearInterval(timerStatus)
    }
  }, [fetchStatus, fetchLive, fetchSystem, fetchRemoteWorkers])

  const activos = useMemo(
    () => (live?.instances ?? []).filter((i) => i.state === 'running').length,
    [live],
  )

  const aplicarWorkers = async (n: number) => {
    if (n < 1) return
    if (n > capacidad) n = capacidad
    setActionLoading('scale')
    setMensaje(null)
    try {
      const res = await api.post('/admin/workers/scale', { workers: n })
      const started: string[] = res.data?.started ?? []
      const stopped: string[] = res.data?.stopped ?? []
      setConfigWorkers(res.data?.configured ?? n)
      configInit.current = true
      if (res.data?.live) setLive(res.data.live)
      const detalle = [
        started.length ? t('arrancados {{list}}', { list: started.join(', ') }) : '',
        stopped.length ? t('parados {{list}}', { list: stopped.join(', ') }) : '',
      ].filter(Boolean).join(' · ')
      setMensaje({
        tipo: res.data?.warning ? 'error' : 'ok',
        texto: res.data?.warning || t('Traductores: {{count}} activos{{detalle}}.', {
          count: res.data?.configured ?? n,
          detalle: detalle ? ` (${detalle})` : '',
        }),
      })
      await Promise.all([fetchStatus(), fetchLive()])
    } catch (err: any) {
      setMensaje({
        tipo: 'error',
        texto: err.response?.data?.message || err.response?.data?.error || t('No se pudieron ajustar los traductores'),
      })
      await fetchLive()
    } finally {
      setActionLoading(null)
    }
  }

  const handleGuardarConfig = async () => {
    setActionLoading('config')
    setMensaje(null)
    try {
      const res = await api.post('/admin/system/workers', {
        type: configType,
        workers: configWorkers,
      })
      if (res.data?.warning) {
        setMensaje({ tipo: 'error', texto: res.data.warning })
      } else {
        setMensaje({ tipo: 'ok', texto: t('Configuración guardada') })
      }
      await Promise.all([fetchStatus(), fetchLive()])
    } catch (err: any) {
      setMensaje({
        tipo: 'error',
        texto: err.response?.data?.message || err.response?.data?.error || t('Error al guardar la configuración'),
      })
    } finally {
      setActionLoading(null)
    }
  }

  const handleStart = async () => {
    setActionLoading('start')
    try {
      await api.post('/admin/workers/start', { type: configType, workers: configWorkers })
      await fetchStatus()
    } catch (err: any) {
      setMensaje({ tipo: 'error', texto: err.response?.data?.error || t('Error al arrancar los traductores') })
    } finally {
      setActionLoading(null)
    }
  }

  const handleStop = async () => {
    setActionLoading('stop')
    try {
      await api.post('/admin/workers/stop')
      await fetchStatus()
    } catch (err: any) {
      setMensaje({ tipo: 'error', texto: err.response?.data?.error || t('Error al parar los traductores') })
    } finally {
      setActionLoading(null)
    }
  }

  const handleService = async (name: string, action: 'start' | 'stop' | 'restart') => {
    setActionLoading(`service:${name}:${action}`)
    try {
      await api.post('/admin/system/service', { name, action })
      await Promise.all([fetchSystem(), fetchLive()])
    } catch (err: any) {
      const accion = action === 'start' ? t('arrancar') : action === 'stop' ? t('parar') : t('reiniciar')
      setMensaje({
        tipo: 'error',
        texto: err.response?.data?.message || err.response?.data?.error || t('No se pudo {{action}} {{name}}', { action: accion, name }),
      })
    } finally {
      setActionLoading(null)
    }
  }

  const handlePrepareGPU = async () => {
    setActionLoading('gpu')
    try {
      await api.post('/admin/system/gpu/prepare')
      await fetchSystem()
    } catch (err: any) {
      setMensaje({
        tipo: 'error',
        texto: err.response?.data?.message || err.response?.data?.error || t('No se pudo preparar la GPU'),
      })
    } finally {
      setActionLoading(null)
    }
  }

  const handleAddRemoteWorker = async () => {
    if (!newWorkerName.trim()) return
    setActionLoading('add')
    try {
      const res = await api.post('/admin/workers/remote', {
        name: newWorkerName,
        capabilities: newWorkerCapabilities,
      })
      setNewWorkerKey(res.data.api_key)
      setNewWorkerName('')
      fetchRemoteWorkers()
    } catch (err: any) {
      setMensaje({ tipo: 'error', texto: err.response?.data?.error || t('Error al crear el worker') })
    } finally {
      setActionLoading(null)
    }
  }

  const handleDeleteRemoteWorker = async (id: number) => {
    if (!confirm(t('¿Eliminar este worker remoto?'))) return
    try {
      await api.delete(`/admin/workers/remote/${id}`)
      fetchRemoteWorkers()
    } catch (err: any) {
      setMensaje({ tipo: 'error', texto: err.response?.data?.error || t('Error al eliminar el worker') })
    }
  }

  const handleToggleRemoteWorker = async (id: number) => {
    try {
      await api.post(`/admin/workers/remote/${id}/toggle`)
      fetchRemoteWorkers()
    } catch (err: any) {
      setMensaje({ tipo: 'error', texto: err.response?.data?.error || t('Error al cambiar el estado') })
    }
  }

  const handleRegenerateKey = async (id: number) => {
    if (!confirm(t('¿Regenerar la clave? La anterior dejará de funcionar.'))) return
    try {
      const res = await api.post(`/admin/workers/remote/${id}/regenerate-key`)
      setNewWorkerKey(res.data.api_key)
    } catch (err: any) {
      setMensaje({ tipo: 'error', texto: err.response?.data?.error || t('Error al regenerar la clave') })
    }
  }

  const modoNativo = status?.mode === 'native'
  const packListo = live?.pack_ready ?? true
  const capacidad = live?.capacity && live.capacity > 0 ? live.capacity : 16
  const workersAplicados = Math.min(configWorkers, capacidad)

  if (loading) {
    return (
      <div className="flex items-center justify-center h-64">
        <Loader2 className="h-8 w-8 animate-spin text-rss-green-phosphor" />
      </div>
    )
  }

  return (
    <div className="space-y-6">
      {/* Cabecera */}
      <div className="flex items-start justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-rss-text-primary flex items-center gap-3">
            <Server className="h-6 w-6 text-rss-green-phosphor" />
            {t('Estado del sistema')}
          </h1>
          <p className="text-sm text-rss-text-secondary mt-1">
            {t('Traducción, traductores, servicios y GPU.')}
          </p>
        </div>
        <button
          onClick={() => { fetchStatus(); fetchSystem(); fetchLive() }}
          className="btn-secondary flex items-center gap-2"
        >
          <RefreshCw className="h-4 w-4" />
          {t('Actualizar')}
        </button>
      </div>

      {mensaje && (
        <div className={`rounded-lg border px-4 py-3 text-sm ${
          mensaje.tipo === 'ok'
            ? 'border-primary-200 bg-primary-50 text-primary-700'
            : 'border-red-200 bg-red-50 text-red-700'
        }`}>
          {mensaje.texto}
        </div>
      )}

      {!packListo && (
        <div className="rounded-lg border border-amber-500/40 bg-amber-900/15 px-4 py-3 text-sm text-amber-200">
          {t('El pack de IA no está instalado: la detección de idioma, el NER, los embeddings y el traductor están parados. Instálalo con')}{' '}
          <span className="font-mono">sudo more-newsctl ai install</span>.
        </div>
      )}

      {/* Métricas principales */}
      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-rss-text-secondary">
            <TrendingUp className="h-4 w-4" /> {t('Traducciones')}
          </div>
          <div className="mt-3 text-3xl font-bold text-rss-text-primary">{fmt(sys?.translations.pending)}</div>
          <div className="text-sm text-rss-text-secondary">{t('pendientes')}</div>
          <div className="mt-3 flex gap-4 text-sm">
            <span className="text-rss-text-secondary">
              <span className="text-rss-green-phosphor font-semibold">{fmt(sys?.translations.done)}</span> {t('hechas')}
            </span>
            <span className="text-rss-text-secondary">
              <span className="text-rss-red font-semibold">{fmt(sys?.translations.error)}</span> {t('con error')}
            </span>
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-rss-text-secondary">
            <Activity className="h-4 w-4" /> {t('Ritmo')}
          </div>
          <div className="mt-3 text-3xl font-bold text-rss-text-primary">{fmt(live?.rate_per_min ?? sys?.translations.rate_per_min)}</div>
          <div className="text-sm text-rss-text-secondary">{t('noticias por minuto')}</div>
          <div className="mt-3 text-sm text-rss-text-secondary">
            {t('{{count}} en los últimos 5 min', { count: fmt(live?.last_5min ?? sys?.translations.last_5min) })}
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-rss-text-secondary">
            <Cpu className="h-4 w-4" /> {t('Equipo')}
          </div>
          <div className="mt-3 text-3xl font-bold text-rss-text-primary">{fmt(sys?.system.cpu_cores)}</div>
          <div className="text-sm text-rss-text-secondary">{t('núcleos de CPU')}</div>
          <div className="mt-3 text-sm text-rss-text-secondary">
            {t('RAM libre {{free}} / {{total}} GB', { free: gb(sys?.system.ram_free_mb), total: gb(sys?.system.ram_total_mb) })}
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-rss-text-secondary">
            <HardDrive className="h-4 w-4" /> {t('Disco')}
          </div>
          <div className="mt-3 text-3xl font-bold text-rss-text-primary">
            {gb(sys?.system.disk_free_mb)} <span className="text-base font-normal text-rss-text-secondary">{t('GB libres')}</span>
          </div>
          <div className="mt-3 text-sm text-rss-text-secondary">
            {t('de {{total}} GB', { total: gb(sys?.system.disk_total_mb) })}
          </div>
          <div className="mt-1 flex flex-wrap gap-x-3 text-sm text-rss-text-secondary">
            <span><span className="text-rss-text-primary font-medium">{fmt(sys?.news.total)}</span> {t('noticias')}</span>
            <span><span className="text-rss-text-primary font-medium">{fmt(sys?.news.feeds)}</span> {t('fuentes')}</span>
          </div>
        </div>
      </div>

      {/* Configuración + Estado actual (mitad y mitad) */}
      <div className="grid gap-6 lg:grid-cols-2">
        <div className="panel">
          <h2 className="text-lg font-semibold text-rss-text-primary mb-4 flex items-center gap-2">
            <Settings className="h-5 w-5" />
            {t('Configuración')}
          </h2>

          <div className="space-y-5">
            <div>
              <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">{t('Tipo de procesado')}</label>
              <div className="grid grid-cols-2 gap-3">
                <button
                  type="button"
                  onClick={() => setConfigType('cpu')}
                  className={`p-3 rounded-lg border-2 transition-all flex flex-col items-center bg-white ${
                    configType === 'cpu'
                      ? 'border-rss-green-phosphor bg-primary-50'
                      : 'border-rss-border hover:border-primary-500/50'
                  }`}
                >
                  <Cpu className="h-6 w-6 text-rss-green-phosphor mb-1" />
                  <span className="font-medium text-rss-text-primary">CPU</span>
                </button>
                <button
                  type="button"
                  onClick={() => setConfigType('gpu')}
                  disabled={!sys?.gpu.detected || !sys.gpu.compatible}
                  title={sys?.gpu.detected ? sys.gpu.reason || 'GPU NVIDIA' : t('Sin GPU NVIDIA detectada')}
                  className={`p-3 rounded-lg border-2 transition-all flex flex-col items-center disabled:opacity-40 ${
                    configType === 'gpu'
                      ? 'border-blue-400 bg-blue-900/30'
                      : 'border-rss-border hover:border-blue-400/50'
                  }`}
                >
                  <Zap className="h-6 w-6 text-blue-400 mb-1" />
                  <span className="font-medium text-rss-text-primary">GPU</span>
                </button>
              </div>
            </div>

            <div>
              <div className="flex items-baseline justify-between mb-2">
                <label className="block text-xs font-mono uppercase text-rss-text-secondary">{t('Número de traductores')}</label>
                <span className="text-xs text-rss-text-secondary">
                  {t('{{activos}} activos de {{total}}', { activos, total: workersAplicados })}
                  {(live?.configured ?? 0) > capacidad
                    ? ` ${t('(la configuración pedía {{count}})', { count: live?.configured ?? 0 })}`
                    : ''}
                </span>
              </div>
              <div className="flex items-center gap-3">
                <button
                  type="button"
                  onClick={() => aplicarWorkers(Math.max(1, workersAplicados - 1))}
                  disabled={actionLoading === 'scale' || workersAplicados <= 1 || !packListo}
                  className="w-10 h-10 rounded-lg bg-rss-bg-secondary text-rss-text-primary hover:bg-rss-green-dim disabled:opacity-40 flex items-center justify-center"
                  title={t('Quitar un worker')}
                >
                  <Minus className="h-4 w-4" />
                </button>
                <div className="w-16 h-10 rounded-lg bg-white border border-rss-border flex items-center justify-center">
                  <span className="text-xl font-bold text-rss-text-primary">
                    {workersAplicados}
                  </span>
                </div>
                <button
                  type="button"
                  onClick={() => aplicarWorkers(Math.min(capacidad, workersAplicados + 1))}
                  disabled={actionLoading === 'scale' || workersAplicados >= capacidad || !packListo}
                  className="w-10 h-10 rounded-lg bg-rss-bg-secondary text-rss-text-primary hover:bg-rss-green-dim disabled:opacity-40 flex items-center justify-center"
                  title={configWorkers >= capacidad ? t('No cabe otro traductor en RAM') : t('Añadir un traductor')}
                >
                  <Plus className="h-4 w-4" />
                </button>
                {actionLoading === 'scale' && <Loader2 className="h-4 w-4 animate-spin text-rss-green-phosphor" />}
                <div className="flex flex-wrap gap-1 ml-auto">
                  {Array.from({ length: Math.min(capacidad, 8) }, (_, i) => i + 1).map((n) => (
                    <button
                      key={n}
                      type="button"
                      onClick={() => aplicarWorkers(n)}
                      disabled={actionLoading === 'scale' || !packListo}
                      className={`w-8 h-8 rounded-md text-sm font-medium transition-colors disabled:opacity-40 ${
                        workersAplicados === n
                          ? 'bg-primary-50 text-gray-900'
                          : 'bg-rss-bg-secondary text-rss-text-secondary hover:bg-rss-green-dim'
                      }`}
                    >
                      {n}
                    </button>
                  ))}
                </div>
              </div>
              <p className="mt-2 text-xs text-rss-text-secondary">
                {t('Cada worker es un proceso independiente con su propia copia de NLLB: ~1,9 GB de memoria de pico. Con la RAM libre caben')}{' '}
                <span className="text-rss-text-secondary font-medium">{capacidad}</span>.
              </p>
            </div>

            <button
              onClick={handleGuardarConfig}
              disabled={actionLoading === 'config'}
              className="btn-primary w-full flex items-center justify-center gap-2 disabled:opacity-50"
            >
              {actionLoading === 'config'
                ? <Loader2 className="h-4 w-4 animate-spin" />
                : <Settings className="h-4 w-4" />}
              {t('Guardar configuración')}
            </button>
          </div>
        </div>

        <div className="panel">
          <h2 className="text-lg font-semibold text-rss-text-primary mb-4 flex items-center gap-2">
            <Server className="h-5 w-5" />
            {t('Estado actual')}
          </h2>

          <div className="space-y-3">
            <div className="flex items-center justify-between p-4 bg-rss-bg-secondary border border-rss-border rounded-lg">
              <span className="font-medium text-rss-text-secondary">{t('Estado')}</span>
              <EstadoBadge state={status?.status ?? 'stopped'} size="lg" />
            </div>

            <div className="flex items-center justify-between p-4 bg-rss-bg-secondary border border-rss-border rounded-lg">
              <span className="font-medium text-rss-text-secondary">{t('Tipo')}</span>
              <span className="text-base font-semibold text-rss-text-primary">
                {status?.type === 'gpu' ? 'GPU' : 'CPU'}
              </span>
            </div>

            <div className="grid grid-cols-2 gap-3">
              <div className="p-4 bg-rss-bg-secondary border border-rss-border rounded-lg">
                <div className="text-xs font-mono uppercase text-rss-text-secondary">{t('Configurados')}</div>
                <div className="text-2xl font-bold text-rss-text-primary mt-1">
                  {fmt(Math.min(live?.configured ?? status?.workers ?? 1, capacidad))}
                </div>
                {(live?.configured ?? 0) > capacidad && (
                  <div className="text-[11px] text-amber-600 mt-1">
                    {t('pedía {{count}} · límite por RAM', { count: live?.configured ?? 0 })}
                  </div>
                )}
              </div>
              <div className="p-4 bg-rss-bg-secondary border border-rss-border rounded-lg">
                <div className="text-xs font-mono uppercase text-rss-text-secondary">{t('Activos')}</div>
                <div className="text-2xl font-bold text-rss-green-phosphor mt-1">{fmt(activos)}</div>
              </div>
            </div>

            <div className="rounded-lg border border-primary-200 p-4">
              <h3 className="text-sm font-semibold text-rss-text-primary mb-3 flex items-center gap-2">
                <TrendingUp className="h-4 w-4 text-rss-green-phosphor" />
                {t('Rendimiento de la traducción')}
              </h3>
              <div className="grid grid-cols-3 gap-3 text-center">
                <div className="p-3 bg-rss-bg-secondary rounded-lg">
                  <div className="text-xl font-bold text-rss-green-phosphor">{fmt(live?.rate_per_min)}</div>
                  <div className="text-xs text-rss-text-secondary">{t('noticias/min')}</div>
                </div>
                <div className="p-3 bg-rss-bg-secondary rounded-lg">
                  <div className="text-xl font-bold text-rss-green-phosphor">{fmt(live?.last_5min)}</div>
                  <div className="text-xs text-rss-text-secondary">{t('últimos 5 min')}</div>
                </div>
                <div className="p-3 bg-rss-bg-secondary rounded-lg">
                  <div className="text-xl font-bold text-rss-green-phosphor">{fmt(tStats?.remote_workers_online)}</div>
                  <div className="text-xs text-rss-text-secondary">{t('remotos en línea')}</div>
                </div>
              </div>
              <div className="text-xs text-rss-text-secondary mt-2">
                {t('{{queue}} pendientes en cola · {{done}} traducidas', { queue: fmt(live?.queue), done: fmt(live?.done) })}
                {live?.error ? ` · ${t('{{count}} con error', { count: fmt(live.error) })}` : ''}
              </div>
            </div>

            {modoNativo ? (
              <p className="text-xs text-rss-text-secondary">
                {t('Los servicios se arrancan y paran en la tabla de abajo; el número de traductores se ajusta arriba con − / +.')}
              </p>
            ) : (
              <div className="flex gap-3 pt-1">
                {status?.status === 'running' ? (
                  <button
                    onClick={handleStop}
                    disabled={actionLoading === 'stop'}
                    className="btn-secondary flex-1 flex items-center justify-center gap-2 border-rss-red/50 text-rss-red hover:bg-rss-red/10"
                  >
                    {actionLoading === 'stop' ? <Loader2 className="h-4 w-4 animate-spin" /> : <Square className="h-4 w-4" />}
                    {t('Parar')}
                  </button>
                ) : (
                  <button
                    onClick={handleStart}
                    disabled={actionLoading === 'start'}
                    className="btn-primary flex-1 flex items-center justify-center gap-2"
                  >
                    {actionLoading === 'start' ? <Loader2 className="h-4 w-4 animate-spin" /> : <Play className="h-4 w-4" />}
                    {t('Arrancar')}
                  </button>
                )}
              </div>
            )}
          </div>
        </div>
      </div>

      {/* Servicios */}
      <div className="panel">
        <div className="flex flex-wrap items-center justify-between gap-2 mb-4">
          <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2">
            <Power className="h-5 w-5" />
            {t('Servicios del sistema')}
          </h2>
          <span className="text-xs text-rss-text-secondary">
            {t('PostgreSQL y el API no se pueden parar desde aquí')}
          </span>
        </div>
        <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
          {(sys?.services ?? []).map((svc) => (
            <div
              key={svc.name}
              className="flex items-center justify-between gap-3 rounded-lg border border-rss-border bg-rss-bg-secondary px-3 py-2.5"
            >
              <div className="min-w-0">
                <div className="text-sm font-medium text-rss-text-primary truncate">{svc.label}</div>
                <div className="text-[11px] font-mono text-rss-text-secondary truncate">{svc.name}</div>
              </div>
              <div className="flex items-center gap-2 shrink-0">
                <EstadoBadge state={svc.status} size="lg" />
                {svc.controllable ? (
                  <div className="flex items-center gap-1">
                    <button
                      onClick={() => handleService(svc.name, svc.status === 'running' ? 'stop' : 'start')}
                      disabled={
                        actionLoading === `service:${svc.name}:stop` ||
                        actionLoading === `service:${svc.name}:start`
                      }
                      className="btn-secondary px-2 py-1.5 text-xs"
                      title={svc.status === 'running' ? t('Parar') : t('Arrancar')}
                    >
                      {actionLoading === `service:${svc.name}:${svc.status === 'running' ? 'stop' : 'start'}`
                        ? <Loader2 className="h-3.5 w-3.5 animate-spin" />
                        : svc.status === 'running' ? <Square className="h-3.5 w-3.5" /> : <Play className="h-3.5 w-3.5" />}
                    </button>
                    <button
                      onClick={() => handleService(svc.name, 'restart')}
                      disabled={actionLoading === `service:${svc.name}:restart`}
                      className="btn-secondary px-2 py-1.5 text-xs"
                      title={t('Reiniciar')}
                    >
                      {actionLoading === `service:${svc.name}:restart`
                        ? <Loader2 className="h-3.5 w-3.5 animate-spin" />
                        : <RotateCw className="h-3.5 w-3.5" />}
                    </button>
                  </div>
                ) : (
                  <span className="text-[11px] text-rss-text-secondary">{t('protegido')}</span>
                )}
              </div>
            </div>
          ))}
        </div>
      </div>

      {/* Workers en tiempo real */}
      <div className="panel">
        <div className="flex flex-wrap items-start justify-between gap-3 mb-4">
          <div>
            <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2">
              <Users className="h-5 w-5" />
              {t('Traductores')}
            </h2>
            <p className="text-xs text-rss-text-secondary mt-1">
              {t('Se refresca cada 3 s. Cada fila es un proceso real; la velocidad sale de')}{' '}
              <span className="font-mono">translation_stats</span>.
            </p>
          </div>
          <div className="flex items-center gap-2">
            <button
              onClick={() => aplicarWorkers(Math.max(1, (live?.configured ?? 1) - 1))}
              disabled={actionLoading === 'scale' || (live?.configured ?? 1) <= 1 || !packListo}
              className="btn-secondary flex items-center gap-1 px-3 py-1.5 text-sm disabled:opacity-40"
            >
              <Minus className="h-3.5 w-3.5" /> {t('Quitar')}
            </button>
            <button
              onClick={() => aplicarWorkers(Math.min(capacidad, (live?.configured ?? 1) + 1))}
              disabled={actionLoading === 'scale' || (live?.configured ?? 1) >= capacidad || !packListo}
              className="btn-primary flex items-center gap-1 px-3 py-1.5 text-sm disabled:opacity-40"
            >
              <Plus className="h-3.5 w-3.5" /> {t('Añadir')}
            </button>
          </div>
        </div>

        <div className="grid gap-6 lg:grid-cols-3">
          <div className="lg:col-span-2">
            <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 mb-4">
              <div className="p-3 rounded-lg bg-rss-bg-secondary">
                <div className="text-[11px] font-mono uppercase text-rss-text-secondary">{t('Instancias')}</div>
                <div className="text-xl font-bold text-rss-text-primary mt-1">{activos}</div>
              </div>
              <div className="p-3 rounded-lg bg-rss-bg-secondary">
                <div className="text-[11px] font-mono uppercase text-rss-text-secondary">{t('Ritmo global')}</div>
                <div className="text-xl font-bold text-rss-green-phosphor mt-1">{fmt(live?.rate_per_min)}</div>
                <div className="text-[11px] text-rss-text-secondary">{t('noticias/min')}</div>
              </div>
              <div className="p-3 rounded-lg bg-rss-bg-secondary">
                <div className="text-[11px] font-mono uppercase text-rss-text-secondary">{t('Cola')}</div>
                <div className="text-xl font-bold text-amber-300 mt-1">{fmt(live?.queue)}</div>
                <div className="text-[11px] text-rss-text-secondary">{t('pendientes')}</div>
              </div>
              <div className="p-3 rounded-lg bg-rss-bg-secondary">
                <div className="text-[11px] font-mono uppercase text-rss-text-secondary">{t('Hechas')}</div>
                <div className="text-xl font-bold text-rss-text-primary mt-1">{fmt(live?.done)}</div>
                <div className="text-[11px] text-rss-text-secondary">{t('{{count}} con error', { count: fmt(live?.error) })}</div>
              </div>
            </div>

            {(live?.workers?.length ?? 0) === 0 ? (
              <div className="rounded-lg border border-dashed border-rss-border px-4 py-8 text-center text-sm text-rss-text-secondary">
                {(live?.instances?.length ?? 0) > 0
                  ? t('Los {{count}} worker(s) están arrancando o cerrando su primer lote; la primera métrica tarda menos de un minuto.', { count: activos })
                  : !packListo
                    ? t('Instala el pack de IA para activar la traducción.')
                    : t('Arranca el servicio Traductor NLLB en la tabla de servicios.')}
              </div>
            ) : (
              <div className="overflow-x-auto">
                <table className="w-full text-sm">
                  <thead>
                    <tr className="text-left text-[11px] uppercase font-mono text-rss-text-secondary border-b border-rss-border">
                      <th className="py-2 pr-3">{t('Worker')}</th>
                      <th className="py-2 pr-3">{t('Estado')}</th>
                      <th className="py-2 pr-3">{t('Media (10 min)')}</th>
                      <th className="py-2 pr-3">{t('Últimos 5 min')}</th>
                      <th className="py-2">{t('Última actividad')}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {live?.workers.map((w) => (
                      <tr key={w.id} className="border-b border-rss-border/70">
                        <td className="py-2 pr-3 font-mono text-xs text-rss-text-secondary">{w.id}</td>
                        <td className="py-2 pr-3"><EstadoBadge state={w.state} /></td>
                        <td className="py-2 pr-3">
                          <div className="flex items-center gap-2">
                            <span className="w-14 h-1.5 bg-rss-bg-secondary rounded-full overflow-hidden">
                              <span
                                className="block h-full rounded-full bg-primary-50"
                                style={{
                                  width: `${Math.min(100, (w.rate_per_min / Math.max(1, live?.rate_per_min || 1)) * 100)}%`,
                                }}
                              />
                            </span>
                            <span className="text-sm font-semibold text-rss-text-primary">
                              {fmt(w.rate_per_min)}
                            </span>
                            <span className="text-[11px] text-rss-text-secondary">{t('/min')}</span>
                          </div>
                        </td>
                        <td className="py-2 pr-3 text-rss-text-secondary">{fmt(w.items_5m)}</td>
                        <td className="py-2 text-rss-text-secondary">
                          {w.last_seen_s < 60
                            ? t('hace {{count}} s', { count: w.last_seen_s })
                            : t('hace {{count}} min', { count: Math.round(w.last_seen_s / 60) })}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="space-y-3">
            <div className="rounded-lg border border-rss-border bg-rss-bg-secondary p-3">
              <div className="text-[11px] font-mono uppercase text-rss-text-secondary mb-1">{t('Ritmo (últimos 2 min)')}</div>
              <Sparkline points={rateHistory} />
              <div className="text-xs text-rss-text-secondary text-right">
                {t('{{count}} noticias/min', { count: fmt(live?.rate_per_min) })}
              </div>
            </div>

            <div className="rounded-lg border border-rss-border bg-rss-bg-secondary p-3">
              <div className="text-[11px] font-mono uppercase text-rss-text-secondary mb-2">
                {t('Instancias ({{tipo}})', { tipo: t('servicios') })}
              </div>
              <div className="space-y-1.5">
                {(live?.instances ?? []).map((inst) => (
                  <div key={inst.id} className="flex items-center justify-between gap-2">
                    <span className="font-mono text-xs text-rss-text-secondary">
                      {t('worker {{id}}', { id: inst.id })}
                    </span>
                    <EstadoBadge state={inst.state} />
                  </div>
                ))}
                {(live?.instances?.length ?? 0) === 0 && (
                  <p className="text-xs text-rss-text-secondary">{t('Ninguna instancia en marcha')}</p>
                )}
              </div>
            </div>
          </div>
        </div>
      </div>

      {/* GPU */}
      <div className="panel">
        <h2 className="text-lg font-semibold text-rss-text-primary mb-4 flex items-center gap-2">
          <Gauge className="h-5 w-5" />
          {t('GPU y traducción acelerada')}
        </h2>
        {!sys?.gpu.detected ? (
          <div className="rounded-lg border border-rss-border bg-rss-bg-secondary p-4">
            <div className="flex items-center gap-2 text-yellow-400 font-medium">
              <AlertTriangle className="h-4 w-4" />
              {t('Sin GPU NVIDIA detectada')}
            </div>
            <p className="text-sm text-rss-text-secondary mt-2">
              {sys?.gpu.reason || t('La traducción seguirá funcionando por CPU.')}
            </p>
          </div>
        ) : (
          <div className="space-y-3">
            <div className="grid grid-cols-2 gap-3 text-sm">
              <div className="p-3 bg-rss-bg-secondary rounded-lg">
                <div className="text-xs text-rss-text-secondary">{t('Tarjeta')}</div>
                <div className="text-rss-text-primary">{sys.gpu.name}</div>
              </div>
              <div className="p-3 bg-rss-bg-secondary rounded-lg">
                <div className="text-xs text-rss-text-secondary">{t('Controlador')}</div>
                <div className="text-rss-text-primary">{sys.gpu.driver}</div>
              </div>
              <div className="p-3 bg-rss-bg-secondary rounded-lg">
                <div className="text-xs text-rss-text-secondary">VRAM</div>
                <div className="text-rss-text-primary">{fmt(sys.gpu.memory_mb)} MB</div>
              </div>
              <div className="p-3 bg-rss-bg-secondary rounded-lg">
                <div className="text-xs text-rss-text-secondary">{t('Compatibilidad')}</div>
                <div className={sys.gpu.compatible ? 'text-rss-green-phosphor' : 'text-yellow-400'}>
                  {sys.gpu.compatible ? t('Compatible con CTranslate2 CUDA') : t('No compatible')}
                </div>
              </div>
            </div>
            {sys.gpu.reason && <p className="text-xs text-yellow-400">{sys.gpu.reason}</p>}
            <div className="flex items-center justify-between rounded-lg border border-rss-border p-3">
              <div className="text-sm">
                <div className="text-rss-text-primary">
                  {sys.gpu.pack_installed
                    ? (sys.gpu.install_hint
                        ? t('Worker NVIDIA activado (device=cuda)')
                        : t('Pack GPU instalado ({{version}})', { version: sys.gpu.pack_version }))
                    : (sys.gpu.install_hint ? t('Worker NVIDIA no activado') : t('Pack CUDA/cuDNN no instalado'))}
                </div>
                <div className="text-xs text-rss-text-secondary">
                  {sys.gpu.install_hint
                    ? (sys.gpu.pack_installed ? t('El traductor usa la GPU') : t('El traductor sigue en CPU'))
                    : sys.gpu.pack_status === 'downloading' ? t('Descargando… {{progress}}%', { progress: sys.gpu.pack_progress })
                    : sys.gpu.pack_status === 'installing' ? t('Instalando…')
                    : sys.gpu.pack_configured ? t('Listo para descargar') : t('Falta configurar MORENEWS_GPU_PACK_URL')}
                </div>
              </div>
              {sys.gpu.pack_installed ? (
                <CheckCircle2 className="h-6 w-6 text-rss-green-phosphor" />
              ) : sys.gpu.install_hint ? (
                <code className="rounded bg-rss-bg-secondary px-2 py-1 text-xs font-mono text-rss-text-primary">
                  {sys.gpu.install_hint}
                </code>
              ) : (
                <button
                  onClick={handlePrepareGPU}
                  disabled={
                    !sys.gpu.compatible || !sys.gpu.pack_configured || actionLoading === 'gpu' ||
                    sys.gpu.pack_status === 'downloading' || sys.gpu.pack_status === 'installing'
                  }
                  className="btn-primary flex items-center gap-2 disabled:opacity-50"
                >
                  {actionLoading === 'gpu' || sys.gpu.pack_status === 'downloading' || sys.gpu.pack_status === 'installing'
                    ? <Loader2 className="h-4 w-4 animate-spin" />
                    : <Download className="h-4 w-4" />}
                  {t('Preparar GPU')}
                </button>
              )}
            </div>
            {sys.gpu.pack_error && <p className="text-xs text-rss-red">{sys.gpu.pack_error}</p>}
          </div>
        )}
      </div>

      {/* Workers remotos */}
      <div className="panel">
        <div className="flex items-center justify-between mb-4">
          <div>
            <h2 className="text-lg font-semibold text-rss-text-primary flex items-center gap-2">
              <Wifi className="h-5 w-5" />
              {t('Traductores remotos')}
            </h2>
            <p className="text-xs text-rss-text-secondary mt-1">
              {t('Equipos externos que se conectan por WebSocket para traducir en paralelo.')}
            </p>
          </div>
          <button onClick={() => setShowAddForm(true)} className="btn-primary flex items-center gap-2">
            <Plus className="h-4 w-4" />
            {t('Añadir worker')}
          </button>
        </div>

        {showAddForm && (
          <div className="mb-6 p-4 bg-rss-bg-secondary rounded-lg">
            <h3 className="font-medium text-rss-text-primary mb-3">{t('Nuevo worker remoto')}</h3>
            <div className="flex gap-3 mb-3">
              <input
                type="text"
                placeholder={t('Nombre del worker')}
                value={newWorkerName}
                onChange={(e) => setNewWorkerName(e.target.value)}
                className="input flex-1"
              />
              <select
                value={newWorkerCapabilities}
                onChange={(e) => setNewWorkerCapabilities(e.target.value)}
                className="input w-32"
              >
                <option value="cpu">CPU</option>
                <option value="gpu">GPU</option>
              </select>
            </div>
            <div className="flex gap-2">
              <button onClick={handleAddRemoteWorker} disabled={actionLoading === 'add'} className="btn-primary">
                {actionLoading === 'add' ? <Loader2 className="h-4 w-4 animate-spin" /> : t('Crear')}
              </button>
              <button onClick={() => { setShowAddForm(false); setNewWorkerKey(null) }} className="btn-secondary">
                {t('Cancelar')}
              </button>
            </div>
          </div>
        )}

        {newWorkerKey && (
          <div className="mb-4 p-4 bg-primary-50 border border-primary-200 rounded-lg">
            <div className="flex items-center gap-2 mb-2">
              <Key className="h-4 w-4 text-rss-green-phosphor" />
              <span className="font-medium text-rss-green-phosphor">{t('Clave de API creada')}</span>
            </div>
            <code className="block p-2 bg-white border border-rss-border rounded text-sm break-all font-mono text-rss-text-primary">
              {newWorkerKey}
            </code>
            <p className="text-sm text-rss-text-secondary mt-2">
              {t('Cópiala ahora: no se volverá a mostrar.')}
            </p>
            <button onClick={() => setNewWorkerKey(null)} className="mt-2 text-sm text-primary-300 underline">
              {t('Ocultar')}
            </button>
          </div>
        )}

        {remoteWorkers.length === 0 ? (
          <p className="text-rss-text-secondary text-center py-8">{t('No hay traductores remotos configurados')}</p>
        ) : (
          <div className="space-y-3">
            {remoteWorkers.map((worker) => (
              <div key={worker.id} className="flex items-center justify-between p-4 bg-rss-bg-secondary border border-rss-border rounded-lg">
                <div className="flex items-center gap-3">
                  <div className={`w-3 h-3 rounded-full ${worker.status === 'online' ? 'bg-emerald-500 animate-pulse' : 'bg-slate-400'}`} />
                  <div>
                    <span className="font-medium text-rss-text-primary">{worker.name}</span>
                    <span className="ml-2 text-sm text-rss-text-secondary font-mono">{worker.capabilities}</span>
                    <span className="ml-3 text-xs text-rss-text-secondary">
                      {worker.status === 'online' ? t('en línea') : worker.status === 'disabled' ? t('desactivado') : worker.status}
                    </span>
                  </div>
                </div>
                <div className="flex items-center gap-2">
                  <button
                    onClick={() => handleToggleRemoteWorker(worker.id)}
                    className="px-3 py-1 text-xs rounded border border-rss-border hover:bg-rss-green-dim"
                  >
                    {worker.status === 'disabled' ? t('Activar') : t('Desactivar')}
                  </button>
                  <button
                    onClick={() => handleRegenerateKey(worker.id)}
                    className="p-2 text-rss-text-secondary hover:text-rss-text-primary"
                    title={t('Regenerar clave de API')}
                  >
                    <Key className="h-4 w-4" />
                  </button>
                  <button
                    onClick={() => handleDeleteRemoteWorker(worker.id)}
                    className="p-2 text-rss-text-secondary hover:text-rss-red"
                    title={t('Eliminar')}
                  >
                    <Trash2 className="h-4 w-4" />
                  </button>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  )
}
