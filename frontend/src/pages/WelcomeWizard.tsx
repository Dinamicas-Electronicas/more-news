// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState } from 'react'
import { apiService, api } from '../services/api'
import { Eye, EyeOff, ShieldCheck } from 'lucide-react'
import { useI18n } from '../i18n/I18nContext'
import { LanguageSwitcher } from '../components/ui/LanguageSwitcher'

interface WelcomeWizardProps {
  onComplete: () => void
}

export function WelcomeWizard({ onComplete }: WelcomeWizardProps) {
  const { t } = useI18n()
  const [password, setPassword] = useState('')
  const [confirm, setConfirm] = useState('')
  const [show, setShow] = useState(false)
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(false)

  const handleSubmit = async (event: React.FormEvent) => {
    event.preventDefault()
    setError('')
    if (password.length < 6) {
      setError(t('La contraseña debe tener al menos 6 caracteres'))
      return
    }
    if (password !== confirm) {
      setError(t('Las contraseñas no coinciden'))
      return
    }
    setLoading(true)
    try {
      const result = await apiService.register('admin@more-news.local', 'admin', password)
      localStorage.setItem('token', result.token)
      localStorage.setItem('user', JSON.stringify(result.user))
      try {
        await api.post('/admin/workers/config', { type: 'cpu', workers: 2 })
      } catch {
        // La configuración de workers no debe impedir terminar el alta.
      }
      try {
        await api.post('/admin/workers/start', { type: 'cpu', workers: 2 })
      } catch {
        // En Windows nativo los workers ya son servicios.
      }
      onComplete()
    } catch (err: any) {
      const message: string = err?.response?.data?.error || err?.response?.data?.message || ''
      setError(message || t('No se pudo crear la cuenta de administrador'))
      setLoading(false)
    }
  }

  return (
    <div className="min-h-screen flex items-center justify-center bg-gradient-to-br from-[#F2FBF6] via-white to-[#EEF4FF] p-6">
      <div className="w-full max-w-md">
        <div className="flex justify-center mb-4">
          <LanguageSwitcher compact />
        </div>
        <div className="text-center mb-8">
          <div className="w-16 h-16 rounded-2xl bg-[#DFF3E8] flex items-center justify-center mx-auto mb-4 shadow-sm">
            <span className="text-2xl font-bold text-[#2E8F68]">R2</span>
          </div>
          <h1 className="text-2xl font-bold text-[#1E2D26]">{t('Bienvenido a More News')}</h1>
          <p className="text-sm text-[#6B7F75] mt-1">{t('Tu agregador de noticias del mundo')}</p>
        </div>

        <form onSubmit={handleSubmit} className="bg-white rounded-2xl border border-[#DCEBE3] shadow-sm p-8">
          <div className="flex items-start gap-3 mb-6">
            <div className="w-10 h-10 rounded-xl bg-[#EAF7F0] flex items-center justify-center flex-shrink-0">
              <ShieldCheck className="h-5 w-5 text-[#2E8F68]" />
            </div>
            <div>
              <h2 className="font-semibold text-[#1E2D26]">{t('Pon tu contraseña de administrador')}</h2>
              <p className="text-xs text-[#6B7F75] mt-1">
                {t('Solo la necesitas para administrar More News en este equipo.')}
              </p>
            </div>
          </div>

          <label htmlFor="admin-password" className="block text-sm font-medium text-[#1E2D26] mb-1">
            {t('Contraseña')}
          </label>
          <div className="relative mb-4">
            <input
              id="admin-password"
              type={show ? 'text' : 'password'}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              className="w-full rounded-xl border border-[#DCEBE3] bg-[#FBFDFC] px-4 py-3 pr-11 text-[#1E2D26] outline-none transition focus:border-[#7CCFA6] focus:ring-2 focus:ring-[#DFF3E8]"
              placeholder={t('Mínimo 6 caracteres')}
              autoFocus
            />
            <button
              type="button"
              onClick={() => setShow(!show)}
              className="absolute right-3 top-3 text-[#7A9187] hover:text-[#2E8F68]"
              aria-label={show ? t('Ocultar contraseña') : t('Mostrar contraseña')}
            >
              {show ? <EyeOff className="h-5 w-5" /> : <Eye className="h-5 w-5" />}
            </button>
          </div>

          <label htmlFor="admin-password-confirm" className="block text-sm font-medium text-[#1E2D26] mb-1">
            {t('Repite la contraseña')}
          </label>
          <input
            id="admin-password-confirm"
            type={show ? 'text' : 'password'}
            value={confirm}
            onChange={(e) => setConfirm(e.target.value)}
            className="w-full rounded-xl border border-[#DCEBE3] bg-[#FBFDFC] px-4 py-3 text-[#1E2D26] outline-none transition focus:border-[#7CCFA6] focus:ring-2 focus:ring-[#DFF3E8]"
            placeholder={t('Repite la contraseña')}
          />

          {error && <p className="mt-3 text-sm text-[#C05050]">{error}</p>}

          <button
            type="submit"
            disabled={loading}
            className="mt-6 w-full rounded-xl bg-[#2E8F68] px-4 py-3 font-semibold text-white transition hover:bg-[#257A59] disabled:cursor-not-allowed disabled:opacity-60"
          >
            {loading ? t('Preparando…') : t('Empezar')}
          </button>

          <p className="mt-4 text-center text-[11px] text-[#8A9A91]">
            {t('Creado por Dinámicas Electrónicas')}
          </p>
        </form>
      </div>
    </div>
  )
}
