// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState, useEffect } from 'react'
import { api } from '../services/api'
import { Users, Shield, ShieldOff, Crown } from 'lucide-react'
import { useI18n } from '../i18n/I18nContext'

interface User {
  id: number
  email: string
  username: string
  is_admin: boolean
  created_at: string
}

export function AdminUsers() {
  const { t, formatDate } = useI18n()
  const [users, setUsers] = useState<User[]>([])
  const [loading, setLoading] = useState(true)
  const [currentUserId, setCurrentUserId] = useState<number | null>(null)

  useEffect(() => {
    const userData = localStorage.getItem('user')
    if (userData) {
      try {
        const user = JSON.parse(userData)
        setCurrentUserId(user.id)
      } catch {}
    }
    fetchUsers()
  }, [])

  const fetchUsers = async () => {
    setLoading(true)
    try {
      const res = await api.get('/admin/users')
      setUsers(res.data.users)
    } catch (err) {
      console.error(err)
    } finally {
      setLoading(false)
    }
  }

  const handlePromote = async (userId: number) => {
    if (!confirm(t('¿Promover este usuario a administrador?'))) return
    try {
      await api.post(`/admin/users/${userId}/promote`)
      fetchUsers()
    } catch (err) {
      console.error(err)
      alert(t('Error al promover usuario'))
    }
  }

  const handleDemote = async (userId: number) => {
    if (!confirm(t('¿Quitar permisos de administrador a este usuario?'))) return
    try {
      await api.post(`/admin/users/${userId}/demote`)
      fetchUsers()
    } catch (err) {
      console.error(err)
      alert(t('Error al quitar permisos'))
    }
  }

  return (
    <div className="p-6 text-rss-text-primary">
      <div className="flex justify-between items-center mb-6">
        <h1 className="text-2xl font-bold flex items-center gap-2 text-rss-text-primary">
          <Users className="h-6 w-6" />
          {t('Gestión de Usuarios')}
        </h1>
      </div>

      {loading ? (
        <div className="text-center py-8">{t('Cargando...')}</div>
      ) : users.length === 0 ? (
        <div className="text-center py-8 text-rss-text-secondary">{t('No hay usuarios')}</div>
      ) : (
        <div className="bg-rss-bg-panel border border-rss-border rounded-lg shadow overflow-hidden">
          <table className="w-full">
            <thead className="bg-rss-bg-secondary">
              <tr>
                <th className="px-4 py-3 text-left">{t('Usuario')}</th>
                <th className="px-4 py-3 text-left">{t('Correo electrónico')}</th>
                <th className="px-4 py-3 text-left">{t('Rol')}</th>
                <th className="px-4 py-3 text-left">{t('Fecha de registro')}</th>
                <th className="px-4 py-3 text-right">{t('Acciones')}</th>
              </tr>
            </thead>
            <tbody>
              {users.map((user) => (
                <tr key={user.id} className="border-t border-rss-border">
                  <td className="px-4 py-3 font-medium">
                    {user.username}
                    {user.id === currentUserId && (
                      <span className="ml-2 text-xs bg-blue-100 text-blue-800 px-2 py-0.5 rounded">{t('Tú')}</span>
                    )}
                  </td>
                  <td className="px-4 py-3 text-rss-text-secondary">{user.email}</td>
                  <td className="px-4 py-3">
                    {user.is_admin ? (
                      <span className="inline-flex items-center gap-1 px-2 py-1 rounded text-xs bg-purple-100 text-purple-800">
                        <Crown className="h-3 w-3" />
                        {t('Admin')}
                      </span>
                    ) : (
                      <span className="px-2 py-1 rounded text-xs bg-rss-bg-secondary text-rss-text-secondary">
                        {t('Usuario')}
                      </span>
                    )}
                  </td>
                  <td className="px-4 py-3 text-rss-text-secondary text-sm">
                    {formatDate(user.created_at, { year: 'numeric', month: 'short', day: 'numeric' })}
                  </td>
                  <td className="px-4 py-3 text-right">
                    {user.id !== currentUserId && (
                      user.is_admin ? (
                        <button
                          onClick={() => handleDemote(user.id)}
                          className="text-red-600 hover:text-red-800 text-sm flex items-center gap-1 ml-auto"
                        >
                          <ShieldOff className="h-4 w-4" />
                          {t('Quitar Admin')}
                        </button>
                      ) : (
                        <button
                          onClick={() => handlePromote(user.id)}
                          className="text-green-600 hover:text-green-800 text-sm flex items-center gap-1 ml-auto"
                        >
                          <Shield className="h-4 w-4" />
                          {t('Hacer Admin')}
                        </button>
                      )
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  )
}
