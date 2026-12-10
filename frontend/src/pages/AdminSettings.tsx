// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useEffect, useState } from 'react'
import { apiService } from '../services/api'
import type { Country } from '../services/api'
import { AlertTriangle, Database, RefreshCw, Download, FileArchive, Rss, Upload } from 'lucide-react'
import { useI18n } from '../i18n/I18nContext'

export function AdminSettings() {
  const { t } = useI18n()
  const [resetting, setResetting] = useState(false)
  const [restoring, setRestoring] = useState(false)
  const [restoreFile, setRestoreFile] = useState<File | null>(null)
  const [message, setMessage] = useState<{ type: 'success' | 'error'; text: string } | null>(null)
  const [paisFilter, setPaisFilter] = useState('')
  const [paises, setPaises] = useState<Country[]>([])

  useEffect(() => {
    apiService.getCountries().then(setPaises).catch(() => setPaises([]))
  }, [])

  const handleExportFeeds = async () => {
    try {
      const blob = await apiService.exportFeeds({ pais_id: paisFilter || undefined })
      const url = window.URL.createObjectURL(blob)
      const a = document.createElement('a')
      a.href = url
      a.download = 'feeds_export.csv'
      document.body.appendChild(a)
      a.click()
      window.URL.revokeObjectURL(url)
      document.body.removeChild(a)
    } catch {
      setMessage({ type: 'error', text: t('Error al exportar feeds') })
    }
  }

  const handleReset = async () => {
    const confirmMsg = t('¿Estás seguro de que quieres BORRAR TODA LA BASE DE DATOS?\n\nEsta acción eliminará:\n- Todas las noticias\n- Todos los feeds\n- Todas las traducciones\n- Todos los favoritos\n- Todos los alias\n\nEsta acción NO se puede deshacer.')
    
    if (!confirm(confirmMsg)) return
    
    if (!confirm(t('¿REALMENTE ESTÁS SEGURO? Escribe "SI" para confirmar.'))) return
    
    const input = prompt(t('Escribe "SI" para confirmar el borrado total:'))
    if (input !== 'SI') {
      setMessage({ type: 'error', text: t('Cancelado: no escribiste "SI"') })
      return
    }

    setResetting(true)
    setMessage(null)
    
    try {
      const result = await apiService.resetDatabase()
      setMessage({ type: 'success', text: result.message })
    } catch (err: any) {
      setMessage({ 
        type: 'error', 
        text: err?.response?.data?.error || t('Error al resetear la base de datos')
      })
    } finally {
      setResetting(false)
    }
  }

  const handleRestore = async () => {
    if (!restoreFile) {
      setMessage({ type: 'error', text: t('Selecciona un archivo de copia de seguridad (.sql o .zip)') })
      return
    }

    if (!confirm(t('¿Restaurar la base de datos?\n\nEsta acción sobrescribirá los datos existentes con el contenido del archivo de copia de seguridad. No se puede deshacer.'))) return

    setRestoring(true)
    setMessage(null)

    try {
      const result = await apiService.restoreDatabase(restoreFile)
      setMessage({ type: 'success', text: result.message })
      setRestoreFile(null)
    } catch (err: any) {
      setMessage({
        type: 'error',
        text: err?.response?.data?.details || err?.response?.data?.error || t('Error al restaurar la base de datos'),
      })
    } finally {
      setRestoring(false)
    }
  }

  return (
    <div className="p-6 text-rss-text-primary">
      <h1 className="text-2xl font-bold mb-6 flex items-center gap-2">
        <Database className="h-6 w-6" />
        {t('Configuración del sistema')}
      </h1>

      {message && (
        <div className={`max-w-2xl mb-6 p-3 rounded-md text-sm ${
          message.type === 'success' 
            ? 'bg-green-50 text-green-800 border border-green-200'
            : 'bg-red-50 text-red-800 border border-red-200'
        }`}>
          {message.text}
        </div>
      )}

      <div className="max-w-2xl space-y-6">
        <div className="bg-rss-bg-panel border border-rss-border rounded-lg shadow p-6">
          <h2 className="text-lg font-semibold mb-4 flex items-center gap-2">
            <AlertTriangle className="h-5 w-5 text-red-600" />
            {t('Zona de Peligro')}
          </h2>
          
          <div className="bg-red-50 border border-red-200 rounded-lg p-4">
            <h3 className="font-medium text-red-800 mb-2">
              {t('Resetear Base de Datos')}
            </h3>
            <p className="text-sm text-red-700 mb-4">
              {t('Eliminará todas las noticias, feeds, traducciones, favoritos y alias. Los usuarios NO serán eliminados. Esta acción no se puede deshacer.')}
            </p>
            
            <button
              onClick={handleReset}
              disabled={resetting}
              className="flex items-center gap-2 px-4 py-2 bg-red-600 text-white rounded-md hover:bg-red-700 disabled:opacity-50 disabled:cursor-not-allowed"
            >
              {resetting ? (
                <>
                  <RefreshCw className="h-4 w-4 animate-spin" />
                  {t('Reseteando...')}
                </>
              ) : (
                <>
                  <AlertTriangle className="h-4 w-4" />
                  {t('Resetear Base de Datos')}
                </>
              )}
            </button>
          </div>
        </div>

        <div className="bg-rss-bg-panel border border-rss-border rounded-lg shadow p-6">
          <h2 className="text-lg font-semibold mb-4 flex items-center gap-2">
            <Download className="h-5 w-5 text-blue-600" />
            {t('Copia de Seguridad')}
          </h2>

          <div className="space-y-4">
              <div className="p-4 border border-rss-border rounded-lg bg-rss-bg-secondary">
                <h3 className="font-medium mb-1 flex items-center gap-2">
                  <Rss className="h-4 w-4 text-blue-600" />
                  {t('Feeds (CSV por país)')}
                </h3>
                <p className="text-sm text-rss-text-secondary mb-4">
                  {t('Descarga un archivo CSV con feeds filtrados por país. Ideal para respaldar fuentes específicas.')}
                </p>
                <div className="flex items-center gap-3 flex-wrap">
                  <select
                    value={paisFilter}
                    onChange={(e) => setPaisFilter(e.target.value)}
                    className="input w-auto"
                  >
                    <option value="">{t('Todos los países')}</option>
                    {paises?.map((pais) => (
                      <option key={pais.id} value={pais.id}>{pais.nombre}</option>
                    ))}
                  </select>
                  <button
                    onClick={handleExportFeeds}
                    className="flex items-center gap-2 px-4 py-2 bg-blue-600 text-white rounded-md hover:bg-blue-700 transition-colors"
                  >
                    <Download className="h-4 w-4" />
                    {t('Descargar Backup Feeds')}
                  </button>
                </div>
              </div>

            <div className="p-4 border border-rss-border rounded-lg bg-rss-bg-secondary">
              <h3 className="font-medium mb-1 flex items-center gap-2">
                <Upload className="h-4 w-4 text-blue-600" />
                {t('Restaurar Base de Datos')}
              </h3>
              <p className="text-sm text-rss-text-secondary mb-4">
                {t('Sube un archivo de copia de seguridad (.sql o .zip) para restaurar la base de datos. La restauración sobrescribe los datos existentes. Se recomienda restaurar después de un reset.')}
              </p>
              <div className="flex items-center gap-3 flex-wrap">
                <input
                  type="file"
                  accept=".sql,.zip"
                  onChange={(e) => setRestoreFile(e.target.files?.[0] ?? null)}
                  className="block w-full max-w-sm text-sm text-rss-text-secondary file:mr-4 file:py-2 file:px-4 file:rounded-md file:border-0 file:bg-blue-600 file:text-white file:cursor-pointer hover:file:bg-blue-700"
                />
                <button
                  onClick={handleRestore}
                  disabled={restoring || !restoreFile}
                  className="flex items-center gap-2 px-4 py-2 bg-blue-600 text-white rounded-md hover:bg-blue-700 disabled:opacity-50 disabled:cursor-not-allowed"
                >
                  {restoring ? (
                    <>
                      <RefreshCw className="h-4 w-4 animate-spin" />
                      {t('Restaurando...')}
                    </>
                  ) : (
                    <>
                      <Upload className="h-4 w-4" />
                      {t('Restaurar Base de Datos')}
                    </>
                  )}
                </button>
              </div>
              {restoreFile && (
                <p className="mt-2 text-sm text-rss-text-secondary">
                  {t('Archivo seleccionado: {{name}}', { name: restoreFile.name })}
                </p>
              )}
            </div>
          </div>
        </div>

        <div className="bg-rss-bg-panel border border-rss-border rounded-lg shadow p-6">
          <h2 className="text-lg font-semibold mb-4">{t('Información del sistema')}</h2>
          <div className="space-y-2 text-sm text-rss-text-secondary">
            <p>• {t('Los alias permiten unificar entidades (ej: "Starmer" → "Keir Starmer")')}</p>
            <p>• {t('Solo los administradores pueden gestionar usuarios y alias')}</p>
            <p>• {t('El primer usuario registrado se convierte en administrador automáticamente')}</p>
          </div>
        </div>
      </div>
    </div>
  )
}
