// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState } from 'react'
import { X } from 'lucide-react'
import { useI18n } from '../i18n/I18nContext'

interface CreateListModalProps {
  isOpen: boolean
  onClose: () => void
  onCreate: (name: string, keywords?: string) => Promise<void>
  mode?: 'create' | 'add-to'
  existingLists?: Array<{ id: number; name: string }>
  selectedListId?: number
  onSelectList?: (id: number) => void
  initialName?: string
  initialKeywords?: string
}

export function CreateListModal({
  isOpen,
  onClose,
  onCreate,
  mode = 'create',
  existingLists = [],
  selectedListId,
  onSelectList,
  initialName = '',
  initialKeywords = '',
}: CreateListModalProps) {
  const { t } = useI18n()
  const [name, setName] = useState(initialName)
  const [keywords, setKeywords] = useState(initialKeywords)
  const [creating, setCreating] = useState(false)

  if (!isOpen) return null

  const handleCreate = async () => {
    if (!name.trim()) return
    setCreating(true)
    console.log('CreateListModal: calling onCreate with:', name.trim(), 'keywords:', keywords.trim())
    try {
      await onCreate(name.trim(), keywords.trim())
      console.log('CreateListModal: onCreate completed')
      setName('')
      setKeywords('')
      onClose()
    } catch (err) {
      console.error('Error creating list:', err)
    } finally {
      setCreating(false)
    }
  }

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'Enter') {
      handleCreate()
    } else if (e.key === 'Escape') {
      onClose()
    }
  }

  if (mode === 'add-to' && existingLists.length > 0) {
    return (
      <div className="fixed inset-0 bg-black/60 flex items-center justify-center z-50 p-4" onClick={onClose}>
        <div
          className="bg-white dark:bg-gray-800 rounded-xl shadow-2xl w-full max-w-md"
          onClick={e => e.stopPropagation()}
        >
          <div className="flex items-center justify-between px-6 py-4 border-b dark:border-gray-700">
            <div>
              <h2 className="text-lg font-bold">{t('Añadir a lista')}</h2>
              <p className="text-sm text-rss-text-secondary mt-0.5">{t('Selecciona una lista o crea una nueva')}</p>
            </div>
            <button onClick={onClose} className="text-rss-text-secondary hover:text-gray-600" title={t('Cerrar')} aria-label={t('Cerrar')}>
              <X className="h-5 w-5" />
            </button>
          </div>

          <div className="p-6">
            {existingLists.length > 0 && (
              <div className="mb-4">
                <label className="block text-sm font-medium text-gray-700 dark:text-gray-200 mb-2">
                  {t('Listas existentes')}
                </label>
                <div className="space-y-2 max-h-48 overflow-y-auto">
                  {existingLists.map(list => (
                    <button
                      key={list.id}
                      onClick={() => {
                        onSelectList?.(list.id)
                      }}
                      className={`w-full text-left px-3 py-2 rounded-lg border transition-colors ${
                        selectedListId === list.id
                          ? 'border-primary-500 bg-primary-50 dark:bg-primary-900/30'
                          : 'border-gray-200 dark:border-gray-600 hover:border-gray-300 dark:hover:border-gray-500'
                      }`}
                    >
                      {list.name}
                    </button>
                  ))}
                </div>
              </div>
            )}
            <div className="border-t dark:border-gray-700 pt-4">
              <label className="block text-sm font-medium text-gray-700 dark:text-gray-200 mb-2">
                {t('O crear nueva lista')}
              </label>
              <div className="space-y-2">
                <input
                  type="text"
                  value={name}
                  onChange={e => setName(e.target.value)}
                  onKeyDown={handleKeyDown}
                  placeholder={t('Nombre de la lista...')}
                  className="input w-full"
                  autoFocus
                />
                <input
                  type="text"
                  value={keywords}
                  onChange={e => setKeywords(e.target.value)}
                  onKeyDown={handleKeyDown}
                  placeholder={t('Palabras clave (separadas por comas)...')}
                  className="input w-full"
                />
                <button
                  onClick={handleCreate}
                  disabled={!name.trim() || creating}
                  className="btn-primary w-full disabled:opacity-50"
                >
                  {creating ? t('Creando...') : t('Crear')}
                </button>
              </div>
            </div>
          </div>
        </div>
      </div>
    )
  }

  // create mode
  return (
    <div className="fixed inset-0 bg-black/60 flex items-center justify-center z-50 p-4" onClick={onClose}>
      <div
        className="bg-white dark:bg-gray-800 rounded-xl shadow-2xl w-full max-w-md"
        onClick={e => e.stopPropagation()}
      >
        <div className="flex items-center justify-between px-6 py-4 border-b dark:border-gray-700">
          <div>
            <h2 className="text-lg font-bold">{t('Nueva lista')}</h2>
            <p className="text-sm text-rss-text-secondary mt-0.5">{t('Crea una lista para agrupar noticias')}</p>
          </div>
          <button onClick={onClose} className="text-rss-text-secondary hover:text-gray-600" title={t('Cerrar')} aria-label={t('Cerrar')}>
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="p-6">
          <label className="block text-sm font-medium text-gray-700 dark:text-gray-200 mb-2">
            {t('Nombre de la lista')}
          </label>
          <input
            type="text"
            value={name}
            onChange={e => setName(e.target.value)}
            onKeyDown={handleKeyDown}
            placeholder={t('ej: Elecciones 2026, Tech News...')}
            className="input w-full mb-4"
            autoFocus
          />
          <label className="block text-sm font-medium text-gray-700 dark:text-gray-200 mb-2">
            {t('Palabras clave')}{' '}
            <span className="text-rss-text-secondary font-normal">{t('(separadas por comas)')}</span>
          </label>
          <input
            type="text"
            value={keywords}
            onChange={e => setKeywords(e.target.value)}
            onKeyDown={handleKeyDown}
            placeholder={t('ej: Biden, elecciones, Estados Unidos')}
            className="input w-full mb-4"
          />
          <p className="text-xs text-rss-text-secondary mb-4">
            {t('El sistema buscará noticias relacionadas con estas palabras clave automáticamente')}
          </p>
          <div className="flex gap-3">
            <button onClick={onClose} className="flex-1 btn-secondary">
              {t('Cancelar')}
            </button>
            <button
              onClick={handleCreate}
              disabled={!name.trim() || creating}
              className="flex-1 btn-primary disabled:opacity-50"
            >
              {creating ? t('Creando...') : t('Crear lista')}
            </button>
          </div>
        </div>
      </div>
    </div>
  )
}
