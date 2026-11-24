// RSS2 — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState, useEffect } from 'react'
import { api } from '../services/api'
import { Cpu, Play, Square, Settings, RefreshCw, Loader2, Server, Wifi, Plus, Trash2, Key, TrendingUp, Activity, HardDrive, Power, RotateCw, Download, Gauge, AlertTriangle, CheckCircle2 } from 'lucide-react'

interface WorkerStatus {
  type: string
  workers: number
  status: string
  running: number
  mode?: 'docker' | 'native'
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

interface RemoteWorker {
  id: number
  name: string
  api_key?: string
  capabilities: string
  status: string
  last_seen?: string
  created_at: string
}

export function AdminWorkers() {
  const [status, setStatus] = useState<WorkerStatus | null>(null)
  const [tStats, setTStats] = useState<TranslationStats | null>(null)
  const [sys, setSys] = useState<SystemInfo | null>(null)
  const [loading, setLoading] = useState(true)
  const [actionLoading, setActionLoading] = useState<string | null>(null)
  const [configType, setConfigType] = useState<'cpu' | 'gpu'>('cpu')
  const [configWorkers, setConfigWorkers] = useState(2)

  const [remoteWorkers, setRemoteWorkers] = useState<RemoteWorker[]>([])
  const [showAddForm, setShowAddForm] = useState(false)
  const [newWorkerName, setNewWorkerName] = useState('')
  const [newWorkerCapabilities, setNewWorkerCapabilities] = useState('cpu')
  const [newWorkerKey, setNewWorkerKey] = useState<string | null>(null)

  const fetchSystem = async () => {
    try {
      const res = await api.get('/admin/system')
      setSys(res.data)
    } catch (err: any) {
      console.error('Error fetching system info:', err)
    }
  }

  const fetchStatus = async () => {
    setLoading(true)
    try {
      const res = await api.get('/admin/workers/status')
      setStatus(res.data)
      setConfigType(res.data.type)
      setConfigWorkers(res.data.workers)

      const statsRes = await api.get('/admin/workers/stats')
      setTStats(statsRes.data)
      await fetchSystem()
    } catch (err: any) {
      console.error('Error fetching status:', err)
    } finally {
      setLoading(false)
    }
  }

  const fetchRemoteWorkers = async () => {
    try {
      const res = await api.get('/admin/workers/remote')
      setRemoteWorkers(res.data)
    } catch (err: any) {
      console.error('Error fetching remote workers:', err)
    }
  }

  useEffect(() => {
    fetchStatus()
    fetchRemoteWorkers()
    const timer = setInterval(fetchSystem, 5000)
    return () => clearInterval(timer)
  }, [])

  const handleStart = async () => {
    setActionLoading('start')
    try {
      await api.post('/admin/workers/start', {
        type: configType,
        workers: configWorkers
      })
      await fetchStatus()
    } catch (err: any) {
      alert(err.response?.data?.error || 'Error starting workers')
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
      alert(err.response?.data?.error || 'Error stopping workers')
    } finally {
      setActionLoading(null)
    }
  }

  const handleConfig = async () => {
    setActionLoading('config')
    try {
      const res = await api.post('/admin/system/workers', {
        type: configType,
        workers: configWorkers
      })
      if (res.data?.warning) alert(res.data.warning)
      await fetchStatus()
    } catch (err: any) {
      alert(err.response?.data?.message || err.response?.data?.error || 'Error saving configuration')
    } finally {
      setActionLoading(null)
    }
  }

  const handleService = async (name: string, action: 'start' | 'stop' | 'restart') => {
    setActionLoading(`service:${name}:${action}`)
    try {
      await api.post('/admin/system/service', { name, action })
      await fetchSystem()
    } catch (err: any) {
      alert(err.response?.data?.message || err.response?.data?.error || `Error al ${action} ${name}`)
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
      alert(err.response?.data?.message || err.response?.data?.error || 'No se pudo preparar la GPU')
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
        capabilities: newWorkerCapabilities
      })
      setNewWorkerKey(res.data.api_key)
      setNewWorkerName('')
      fetchRemoteWorkers()
    } catch (err: any) {
      alert(err.response?.data?.error || 'Error creating worker')
    } finally {
      setActionLoading(null)
    }
  }

  const handleDeleteRemoteWorker = async (id: number) => {
    if (!confirm('Delete this remote worker?')) return
    try {
      await api.delete(`/admin/workers/remote/${id}`)
      fetchRemoteWorkers()
    } catch (err: any) {
      alert(err.response?.data?.error || 'Error deleting worker')
    }
  }

  const handleToggleRemoteWorker = async (id: number) => {
    try {
      await api.post(`/admin/workers/remote/${id}/toggle`)
      fetchRemoteWorkers()
    } catch (err: any) {
      alert(err.response?.data?.error || 'Error changing status')
    }
  }

  const handleRegenerateKey = async (id: number) => {
    if (!confirm('Regenerate API key? The previous one will stop working.')) return
    try {
      const res = await api.post(`/admin/workers/remote/${id}/regenerate-key`)
      setNewWorkerKey(res.data.api_key)
    } catch (err: any) {
      alert(err.response?.data?.error || 'Error regenerating key')
    }
  }

  if (loading) {
    return (
      <div className="flex items-center justify-center h-64">
        <Loader2 className="h-8 w-8 animate-spin text-primary-50" />
      </div>
    )
  }

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold text-gray-50 flex items-center gap-3">
            <Server className="h-6 w-6 text-primary-50" />
            System Status
          </h1>
          <p className="text-sm text-gray-400 mt-1">Monitorización, traducciones, workers, servicios y GPU</p>
        </div>
        <button
          onClick={() => { fetchStatus(); fetchSystem() }}
          className="btn-secondary flex items-center gap-2"
        >
          <RefreshCw className="h-4 w-4" />
          Refresh
        </button>
      </div>

      {/* Live system metrics */}
      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-gray-400">
            <TrendingUp className="h-4 w-4" /> Traducciones
          </div>
          <div className="mt-3 text-3xl font-bold text-gray-50">{sys?.translations.pending ?? '—'}</div>
          <div className="text-xs text-gray-500">pendientes</div>
          <div className="mt-3 flex gap-4 text-xs text-gray-400">
            <span><span className="text-primary-50 font-semibold">{sys?.translations.done ?? 0}</span> hechas</span>
            <span><span className="text-rss-red font-semibold">{sys?.translations.error ?? 0}</span> errores</span>
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-gray-400">
            <Activity className="h-4 w-4" /> Ritmo
          </div>
          <div className="mt-3 text-3xl font-bold text-gray-50">{sys?.translations.rate_per_min ?? 0}</div>
          <div className="text-xs text-gray-500">noticias/minuto</div>
          <div className="mt-3 text-xs text-gray-400">{sys?.translations.last_5min ?? 0} en los últimos 5 min</div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-gray-400">
            <Cpu className="h-4 w-4" /> Equipo
          </div>
          <div className="mt-3 text-3xl font-bold text-gray-50">{sys?.system.cpu_cores ?? '—'}</div>
          <div className="text-xs text-gray-500">núcleos de CPU</div>
          <div className="mt-3 text-xs text-gray-400">
            RAM libre {sys ? (sys.system.ram_free_mb / 1024).toFixed(1) : '—'} / {sys ? (sys.system.ram_total_mb / 1024).toFixed(1) : '—'} GB
          </div>
        </div>

        <div className="panel">
          <div className="flex items-center gap-2 text-xs uppercase font-mono text-gray-400">
            <HardDrive className="h-4 w-4" /> Disco
          </div>
          <div className="mt-3 text-3xl font-bold text-gray-50">
            {sys ? (sys.system.disk_free_mb / 1024).toFixed(1) : '—'} <span className="text-base font-normal text-gray-400">GB libres</span>
          </div>
          <div className="mt-3 text-xs text-gray-400">
            de {sys ? (sys.system.disk_total_mb / 1024).toFixed(1) : '—'} GB · {sys?.news.total ?? 0} noticias · {sys?.news.feeds ?? 0} feeds
          </div>
        </div>
      </div>

      <div className="grid gap-6 lg:grid-cols-2">
        {/* Configuration */}
        <div className="panel">
          <h2 className="text-lg font-semibold text-gray-50 mb-4 flex items-center gap-2">
            <Settings className="h-5 w-5" />
            Configuration
          </h2>

          {status?.mode === 'native' && (
            <div className="mb-4 rounded-lg border border-primary-500/20 bg-primary-900/10 p-3 text-xs text-gray-300">
              Al guardar, el tipo (CPU/GPU) y los workers se aplican al servicio
              <span className="font-mono"> RSS2Translator</span> y se reinicia. Los servicios se controlan en la tabla inferior.
            </div>
          )}

          <div className="space-y-4">
            <div>
              <label className="block text-xs font-mono uppercase text-gray-400 mb-2">Processing Type</label>
              <div className="grid grid-cols-2 gap-3">
                <button
                  type="button"
                  onClick={() => setConfigType('cpu')}
                  className={`p-3 rounded-lg border-2 transition-all flex flex-col items-center ${
                    configType === 'cpu'
                      ? 'border-primary-50 bg-primary-900/30'
                      : 'border-gray-700 hover:border-primary-500/50'
                  }`}
                >
                  <Cpu className="h-6 w-6 text-primary-50 mb-1" />
                  <span className="font-medium text-gray-50">CPU</span>
                </button>
                <button
                  type="button"
                  onClick={() => setConfigType('gpu')}
                  className={`p-3 rounded-lg border-2 transition-all flex flex-col items-center ${
                    configType === 'gpu'
                      ? 'border-blue-400 bg-blue-900/30'
                      : 'border-gray-700 hover:border-blue-400/50'
                  }`}
                >
                  <svg className="h-6 w-6 text-blue-400 mb-1" viewBox="0 0 24 24" fill="currentColor">
                    <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm-1 17.93c-3.95-.49-7-3.85-7-7.93 0-.62.08-1.21.21-1.79L9 15v1c0 1.1.9 2 2 2v1.93zm6.9-2.54c-.26-.81-1-1.39-1.9-1.39h-1v-3c0-.55-.45-1-1-1H8v-2h2c.55 0 1-.45 1-1V7h2c1.1 0 2-.9 2-2v-.41c2.93 1.19 5 4.06 5 7.41 0 2.08-.8 3.97-2.1 5.39z"/>
                  </svg>
                  <span className="font-medium text-gray-50">GPU</span>
                </button>
              </div>
            </div>

            <div>
              <label className="block text-xs font-mono uppercase text-gray-400 mb-2">Number of Workers</label>
              <div className="flex flex-wrap gap-2">
                {[1, 2, 3, 4, 5, 6, 7, 8].map((num) => (
                  <button
                    key={num}
                    type="button"
                    onClick={() => setConfigWorkers(num)}
                    className={`w-10 h-10 rounded-lg font-medium transition-all ${
                      configWorkers === num
                        ? 'bg-primary-50 text-gray-900'
                        : 'bg-gray-800 text-gray-300 hover:bg-gray-700'
                    }`}
                  >
                    {num}
                  </button>
                ))}
              </div>
            </div>

            <button
              onClick={handleConfig}
              disabled={actionLoading === 'config'}
              className="btn-primary w-full flex items-center justify-center gap-2 disabled:opacity-50"
            >
              {actionLoading === 'config' ? (
                <Loader2 className="h-4 w-4 animate-spin" />
              ) : (
                <Settings className="h-4 w-4" />
              )}
              Save Configuration
            </button>
          </div>
        </div>

        {/* Current Status */}
        <div className="panel">
          <h2 className="text-lg font-semibold text-gray-50 mb-4 flex items-center gap-2">
            <Server className="h-5 w-5" />
            Current Status
          </h2>

          <div className="space-y-4">
            <div className="flex items-center justify-between p-4 bg-gray-800 rounded-lg">
              <span className="font-medium text-gray-300">Status</span>
              <span className={`px-3 py-1 rounded-full text-sm font-medium ${
                status?.status === 'running'
                  ? 'bg-primary-900/30 text-primary-50 border border-primary-500/30'
                  : 'bg-gray-700 text-gray-300'
              }`}>
                {status?.status === 'running' ? 'Active' : 'Stopped'}
              </span>
            </div>

            <div className="flex items-center justify-between p-4 bg-gray-800 rounded-lg">
              <span className="font-medium text-gray-300">Type</span>
              <span className={`px-3 py-1 rounded-full text-sm font-medium ${
                status?.type === 'gpu'
                  ? 'bg-blue-900/30 text-blue-400 border border-blue-500/30'
                  : 'bg-primary-900/30 text-primary-50 border border-primary-500/30'
              }`}>
                {status?.type === 'gpu' ? 'GPU' : 'CPU'}
              </span>
            </div>

            <div className="flex items-center justify-between p-4 bg-gray-800 rounded-lg">
              <span className="font-medium text-gray-300">Workers Configured</span>
              <span className="text-lg font-bold text-gray-50">{status?.workers}</span>
            </div>

            <div className="flex items-center justify-between p-4 bg-gray-800 rounded-lg">
              <span className="font-medium text-gray-300">Active Workers</span>
              <span className="text-lg font-bold text-primary-50">{Math.max(tStats?.active_workers ?? 0, status?.running ?? 0)}</span>
            </div>

            <div className="rounded-lg border border-primary-500/20 p-4">
              <h3 className="text-sm font-semibold text-gray-50 mb-3 flex items-center gap-2">
                <TrendingUp className="h-4 w-4 text-primary-50" />
                Translation Performance
              </h3>
              <div className="grid grid-cols-3 gap-3 text-center">
                <div className="p-3 bg-gray-800 rounded-lg">
                  <div className="text-xl font-bold text-primary-50">{tStats?.rate_per_second ?? 0}</div>
                  <div className="text-xs text-gray-500">news/sec</div>
                </div>
                <div className="p-3 bg-gray-800 rounded-lg">
                  <div className="text-xl font-bold text-primary-50">{tStats?.rate_per_minute ?? 0}</div>
                  <div className="text-xs text-gray-500">news/min</div>
                </div>
                <div className="p-3 bg-gray-800 rounded-lg">
                  <div className="text-xl font-bold text-primary-50">{tStats?.translations_last_1min ?? 0}</div>
                  <div className="text-xs text-gray-500">last 1 min</div>
                </div>
              </div>
              <div className="text-xs text-gray-500 mt-2">
                {tStats?.translations_last_5min ?? 0} translated in last 5 min · {tStats?.remote_workers_online ?? 0} remote online
              </div>
            </div>

            <div className="flex gap-3 pt-2">
              {status?.mode === 'native' ? (
                <p className="text-xs text-gray-500">
                  Inicia, para o reinicia <span className="font-mono">RSS2Translator</span> en la
                  tabla de servicios de abajo. La configuración se aplica al guardar.
                </p>
              ) : status?.status === 'running' ? (
                <button
                  onClick={handleStop}
                  disabled={actionLoading === 'stop'}
                  className="btn-secondary flex-1 flex items-center justify-center gap-2 border-rss-red/50 text-rss-red hover:bg-rss-red/10"
                >
                  {actionLoading === 'stop' ? (
                    <Loader2 className="h-4 w-4 animate-spin" />
                  ) : (
                    <Square className="h-4 w-4" />
                  )}
                  Stop
                </button>
              ) : (
                <button
                  onClick={handleStart}
                  disabled={actionLoading === 'start'}
                  className="btn-primary flex-1 flex items-center justify-center gap-2"
                >
                  {actionLoading === 'start' ? (
                    <Loader2 className="h-4 w-4 animate-spin" />
                  ) : (
                    <Play className="h-4 w-4" />
                  )}
                  Start
                </button>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Windows services */}
      <div className="panel">
        <div className="flex items-center justify-between mb-4">
          <h2 className="text-lg font-semibold text-gray-50 flex items-center gap-2">
            <Power className="h-5 w-5" />
            Servicios de Windows
          </h2>
          <span className="text-xs text-gray-500">RSS2Postgres y RSS2Server no se pueden parar desde aquí</span>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-xs uppercase font-mono text-gray-500 border-b border-gray-800">
                <th className="py-2 pr-4">Servicio</th>
                <th className="py-2 pr-4">Estado</th>
                <th className="py-2 text-right">Acciones</th>
              </tr>
            </thead>
            <tbody>
              {sys?.services.map((svc) => (
                <tr key={svc.name} className="border-b border-gray-800/60">
                  <td className="py-2 pr-4">
                    <div className="text-gray-200">{svc.label}</div>
                    <div className="text-[11px] font-mono text-gray-500">{svc.name}</div>
                  </td>
                  <td className="py-2 pr-4">
                    <span className={`px-2 py-0.5 rounded-full text-xs font-medium border ${
                      svc.status === 'running'
                        ? 'bg-primary-900/30 text-primary-50 border-primary-500/30'
                        : svc.status === 'starting' || svc.status === 'stopping'
                        ? 'bg-yellow-900/20 text-yellow-400 border-yellow-500/30'
                        : 'bg-gray-800 text-gray-400 border-gray-700'
                    }`}>
                      {svc.status === 'running' ? 'En ejecución'
                        : svc.status === 'starting' ? 'Arrancando'
                        : svc.status === 'stopping' ? 'Parando'
                        : svc.status === 'not_installed' ? 'No instalado'
                        : 'Parado'}
                    </span>
                  </td>
                  <td className="py-2 text-right whitespace-nowrap">
                    {svc.controllable ? (
                      <>
                        <button
                          onClick={() => handleService(svc.name, svc.status === 'running' ? 'stop' : 'start')}
                          disabled={actionLoading === `service:${svc.name}:stop` || actionLoading === `service:${svc.name}:start`}
                          className="btn-secondary px-2 py-1 text-xs mr-2"
                          title={svc.status === 'running' ? 'Parar' : 'Iniciar'}
                        >
                          {actionLoading === `service:${svc.name}:${svc.status === 'running' ? 'stop' : 'start'}`
                            ? <Loader2 className="h-3 w-3 animate-spin" />
                            : svc.status === 'running' ? <Square className="h-3 w-3" /> : <Play className="h-3 w-3" />}
                        </button>
                        <button
                          onClick={() => handleService(svc.name, 'restart')}
                          disabled={actionLoading === `service:${svc.name}:restart`}
                          className="btn-secondary px-2 py-1 text-xs"
                          title="Reiniciar"
                        >
                          {actionLoading === `service:${svc.name}:restart`
                            ? <Loader2 className="h-3 w-3 animate-spin" />
                            : <RotateCw className="h-3 w-3" />}
                        </button>
                      </>
                    ) : (
                      <span className="text-xs text-gray-600">protegido</span>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      {/* GPU */}
      <div className="panel">
        <h2 className="text-lg font-semibold text-gray-50 mb-4 flex items-center gap-2">
          <Gauge className="h-5 w-5" />
          GPU y traducción acelerada
        </h2>
        {!sys?.gpu.detected ? (
          <div className="rounded-lg border border-gray-700 bg-gray-800/60 p-4">
            <div className="flex items-center gap-2 text-yellow-400 font-medium">
              <AlertTriangle className="h-4 w-4" />
              Sin GPU NVIDIA detectada
            </div>
            <p className="text-sm text-gray-400 mt-2">{sys?.gpu.reason || 'La traducción seguirá funcionando por CPU.'}</p>
          </div>
        ) : (
          <div className="space-y-3">
            <div className="grid grid-cols-2 gap-3 text-sm">
              <div className="p-3 bg-gray-800 rounded-lg">
                <div className="text-xs text-gray-500">Tarjeta</div>
                <div className="text-gray-200">{sys.gpu.name}</div>
              </div>
              <div className="p-3 bg-gray-800 rounded-lg">
                <div className="text-xs text-gray-500">Controlador</div>
                <div className="text-gray-200">{sys.gpu.driver}</div>
              </div>
              <div className="p-3 bg-gray-800 rounded-lg">
                <div className="text-xs text-gray-500">VRAM</div>
                <div className="text-gray-200">{sys.gpu.memory_mb} MB</div>
              </div>
              <div className="p-3 bg-gray-800 rounded-lg">
                <div className="text-xs text-gray-500">Compatibilidad</div>
                <div className={sys.gpu.compatible ? 'text-primary-50' : 'text-yellow-400'}>
                  {sys.gpu.compatible ? 'Compatible con CTranslate2 CUDA' : 'No compatible'}
                </div>
              </div>
            </div>
            {sys.gpu.reason && <p className="text-xs text-yellow-400">{sys.gpu.reason}</p>}
            <div className="flex items-center justify-between rounded-lg border border-gray-700 p-3">
              <div className="text-sm">
                <div className="text-gray-200">
                  {sys.gpu.pack_installed ? `Pack GPU instalado (${sys.gpu.pack_version})` : 'Pack CUDA/cuDNN no instalado'}
                </div>
                <div className="text-xs text-gray-500">
                  {sys.gpu.pack_status === 'downloading' ? `Descargando… ${sys.gpu.pack_progress}%`
                    : sys.gpu.pack_status === 'installing' ? 'Instalando…'
                    : sys.gpu.pack_configured ? 'Listo para descargar' : 'Falta configurar RSS2_GPU_PACK_URL'}
                </div>
              </div>
              {sys.gpu.pack_installed ? (
                <CheckCircle2 className="h-6 w-6 text-primary-50" />
              ) : (
                <button
                  onClick={handlePrepareGPU}
                  disabled={!sys.gpu.compatible || !sys.gpu.pack_configured || actionLoading === 'gpu' || sys.gpu.pack_status === 'downloading' || sys.gpu.pack_status === 'installing'}
                  className="btn-primary flex items-center gap-2 disabled:opacity-50"
                >
                  {actionLoading === 'gpu' || sys.gpu.pack_status === 'downloading' || sys.gpu.pack_status === 'installing'
                    ? <Loader2 className="h-4 w-4 animate-spin" />
                    : <Download className="h-4 w-4" />}
                  Preparar GPU
                </button>
              )}
            </div>
            {sys.gpu.pack_error && <p className="text-xs text-rss-red">{sys.gpu.pack_error}</p>}
          </div>
        )}
      </div>

      {/* Remote Workers */}
      <div className="panel">
        <div className="flex items-center justify-between mb-4">
          <h2 className="text-lg font-semibold text-gray-50 flex items-center gap-2">
            <Wifi className="h-5 w-5" />
            Remote Workers
          </h2>
          <button
            onClick={() => setShowAddForm(true)}
            className="btn-primary flex items-center gap-2"
          >
            <Plus className="h-4 w-4" />
            Add Worker
          </button>
        </div>

        {showAddForm && (
          <div className="mb-6 p-4 bg-gray-800 rounded-lg">
            <h3 className="font-medium text-gray-50 mb-3">New Remote Worker</h3>
            <div className="flex gap-3 mb-3">
              <input
                type="text"
                placeholder="Worker name"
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
              <button
                onClick={handleAddRemoteWorker}
                disabled={actionLoading === 'add'}
                className="btn-primary"
              >
                {actionLoading === 'add' ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Create'}
              </button>
              <button
                onClick={() => { setShowAddForm(false); setNewWorkerKey(null) }}
                className="btn-secondary"
              >
                Cancel
              </button>
            </div>
          </div>
        )}

        {newWorkerKey && (
          <div className="mb-4 p-4 bg-primary-900/20 border border-primary-500/30 rounded-lg">
            <div className="flex items-center gap-2 mb-2">
              <Key className="h-4 w-4 text-primary-50" />
              <span className="font-medium text-primary-50">API Key Created</span>
            </div>
            <code className="block p-2 bg-gray-900 rounded text-sm break-all font-mono text-gray-300">
              {newWorkerKey}
            </code>
            <p className="text-sm text-gray-400 mt-2">
              Copy this key. It will not be shown again.
            </p>
            <button
              onClick={() => setNewWorkerKey(null)}
              className="mt-2 text-sm text-primary-300 underline"
            >
              Hide
            </button>
          </div>
        )}

        {remoteWorkers.length === 0 ? (
          <p className="text-gray-500 text-center py-8">No remote workers configured</p>
        ) : (
          <div className="space-y-3">
            {remoteWorkers.map((worker) => (
              <div key={worker.id} className="flex items-center justify-between p-4 bg-gray-800 rounded-lg">
                <div className="flex items-center gap-3">
                  <div className={`w-3 h-3 rounded-full ${worker.status === 'online' ? 'bg-primary-50 animate-pulse' : 'bg-gray-600'}`} />
                  <div>
                    <span className="font-medium text-gray-50">{worker.name}</span>
                    <span className="ml-2 text-sm text-gray-500 font-mono">{worker.capabilities}</span>
                  </div>
                </div>
                <div className="flex items-center gap-2">
                  <button
                    onClick={() => handleToggleRemoteWorker(worker.id)}
                    className="px-3 py-1 text-xs rounded border border-gray-700 hover:bg-gray-700"
                  >
                    {worker.status === 'disabled' ? 'Enable' : 'Disable'}
                  </button>
                  <button
                    onClick={() => handleRegenerateKey(worker.id)}
                    className="p-2 text-gray-400 hover:text-gray-200"
                    title="Regenerate API Key"
                  >
                    <Key className="h-4 w-4" />
                  </button>
                  <button
                    onClick={() => handleDeleteRemoteWorker(worker.id)}
                    className="p-2 text-gray-400 hover:text-rss-red"
                    title="Delete"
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
