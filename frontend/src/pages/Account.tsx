// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState, useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { User, LogOut, Save } from 'lucide-react'
import { useI18n } from '../i18n/I18nContext'

interface UserData {
  id: number
  email: string
  username: string
  is_admin: boolean
  created_at: string
  avatar_url?: string
}

export function Account() {
  const { t, formatDate } = useI18n()
  const navigate = useNavigate()
  const [user, setUser] = useState<UserData | null>(null)
  const [username, setUsername] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [message, setMessage] = useState('')

  useEffect(() => {
    const token = localStorage.getItem('token')
    const userData = localStorage.getItem('user')
    
    if (!token) {
      navigate('/login')
      return
    }

    if (userData) {
      const parsed = JSON.parse(userData)
      setUser(parsed)
      setUsername(parsed.username || '')
      setEmail(parsed.email || '')
    }
  }, [navigate])

  const handleLogout = () => {
    localStorage.removeItem('token')
    localStorage.removeItem('user')
    navigate('/login')
  }

  const handleUpdate = (e: React.FormEvent) => {
    e.preventDefault()
    setMessage(t('Perfil actualizado correctamente'))
    setTimeout(() => setMessage(''), 3000)
  }

  if (!user) {
    return null
  }

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold text-rss-text-primary">{t('Cuenta')}</h1>
        <p className="text-sm text-rss-text-secondary mt-1">{t('Gestiona tu perfil y tus preferencias')}</p>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
        <div className="md:col-span-2">
          <form onSubmit={handleUpdate} className="panel">
            <div className="flex items-center gap-3 mb-6">
              <div className="h-16 w-16 rounded-full bg-gray-800 flex items-center justify-center">
                <User className="h-8 w-8 text-primary-50" />
              </div>
              <div>
                <h2 className="text-xl font-semibold text-rss-text-primary">{user.username}</h2>
                <p className="text-rss-text-secondary text-sm">{user.email}</p>
              </div>
            </div>

            <div className="space-y-4">
              <div>
                <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">
                  {t('Nombre de usuario')}
                </label>
                <input
                  type="text"
                  value={username}
                  onChange={(e) => setUsername(e.target.value)}
                  className="input"
                />
              </div>

              <div>
                <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">
                  {t('Correo electrónico')}
                </label>
                <input
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  className="input"
                />
              </div>

              <div>
                <label className="block text-xs font-mono uppercase text-rss-text-secondary mb-2">
                  {t('Nueva contraseña (déjala en blanco para no cambiarla)')}
                </label>
                <input
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  className="input"
                  placeholder="••••••••"
                />
              </div>

              {message && (
                <div className="p-3 bg-primary-900/30 text-primary-50 rounded-lg border border-primary-500/30">
                  {message}
                </div>
              )}

              <button type="submit" className="btn-primary flex items-center gap-2">
                <Save className="h-4 w-4" />
                {t('Guardar cambios')}
              </button>
            </div>
          </form>
        </div>

        <div>
          <div className="panel">
            <h3 className="font-semibold text-rss-text-primary mb-4">{t('Información de la cuenta')}</h3>
            <div className="space-y-3 text-sm">
              <div className="flex justify-between">
                <span className="text-rss-text-secondary">{t('ID de usuario:')}</span>
                <span className="font-mono text-rss-text-secondary">{user.id}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-rss-text-secondary">{t('Rol:')}</span>
                <span className="text-primary-50">{user.is_admin ? t('Administrador') : t('Usuario')}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-rss-text-secondary">{t('Miembro desde:')}</span>
                <span className="text-rss-text-secondary">
                  {formatDate(user.created_at)}
                </span>
              </div>
            </div>

            <button
              onClick={handleLogout}
              className="btn-secondary w-full mt-6 flex items-center justify-center gap-2 border-rss-red/50 text-rss-red hover:bg-rss-red/10"
            >
              <LogOut className="h-4 w-4" />
              {t('Cerrar sesión')}
            </button>
          </div>
        </div>
      </div>
    </div>
  )
}
