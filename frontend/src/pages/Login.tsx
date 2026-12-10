// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { useState, useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { apiService, api } from '../services/api'
import { useI18n } from '../i18n/I18nContext'

export function Login() {
  const { t } = useI18n()
  const navigate = useNavigate()
  const [isLogin, setIsLogin] = useState(true)
  const [form, setForm] = useState({ email: '', password: '', username: '' })
  const [confirmPassword, setConfirmPassword] = useState('')
  const [error, setError] = useState('')
  const [successMessage, setSuccessMessage] = useState('')
  const [sessionExpired] = useState<boolean>(
    () => new URLSearchParams(window.location.search).get('expired') === '1',
  )

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault()
    setError('')
    setSuccessMessage('')
    
    if (!isLogin && form.password !== confirmPassword) {
      setError(t('Las contraseñas no coinciden'))
      return
    }
    
    try {
      if (isLogin) {
        const { token, user } = await apiService.login(form.email, form.password)
        localStorage.setItem('token', token)
        localStorage.setItem('user', JSON.stringify(user))
      } else {
        const result = await apiService.register(form.email, form.username, form.password)
        localStorage.setItem('token', result.token)
        localStorage.setItem('user', JSON.stringify(result.user))
        
        if (result.is_first_user) {
          setSuccessMessage(t('🎉 ¡Felicidades! Has sido registrado como ADMINISTRADOR del sistema.'))
          setTimeout(() => navigate('/'), 3000)
          return
        }
      }
      navigate('/')
    } catch (err: any) {
      const apiError: string = err.response?.data?.error || ''
      if (err.response?.status === 409 || /already registered|duplicate/i.test(apiError)) {
        setError(t('Ese email o usuario ya está registrado. Inicia sesión en lugar de registrarte.'))
      } else {
        setError(apiError || t('Error al iniciar sesión'))
      }
    }
  }

  return (
    <div className="max-w-md mx-auto">
      <div className="card p-8">
        <h1 className="text-2xl font-bold text-center mb-2">
          {isLogin ? t('Iniciar sesión') : t('Registrarse')}
        </h1>
        
        {successMessage && (
          <div className="bg-green-100 border border-green-400 text-green-700 px-4 py-3 rounded mb-4 text-center">
            {successMessage}
          </div>
        )}
        
        {sessionExpired && !successMessage && (
          <div className="bg-yellow-100 border border-yellow-400 text-yellow-700 px-4 py-3 rounded mb-4 text-center">
            {t('Tu sesión ha expirado. Inicia sesión de nuevo.')}
          </div>
        )}
        
        <form onSubmit={handleSubmit} className="space-y-4">
          {!isLogin && (
            <>
              <input
                type="text"
                placeholder={t('Nombre de usuario')}
                value={form.username}
                onChange={(e) => setForm({ ...form, username: e.target.value })}
                className="input"
                required
              />
            </>
          )}
          <input
            type="email"
            placeholder={t('Correo electrónico')}
            value={form.email}
            onChange={(e) => setForm({ ...form, email: e.target.value })}
            className="input"
            required
          />
          <input
            type="password"
            placeholder={t('Contraseña')}
            value={form.password}
            onChange={(e) => setForm({ ...form, password: e.target.value })}
            className="input"
            required
          />
          
          {!isLogin && (
            <input
              type="password"
              placeholder={t('Confirmar contraseña')}
              value={confirmPassword}
              onChange={(e) => setConfirmPassword(e.target.value)}
              className="input"
              required
            />
          )}
          
          {error && <p className="text-red-600 text-sm">{error}</p>}
          
          <button type="submit" className="btn-primary w-full">
            {isLogin ? t('Iniciar sesión') : t('Registrarse')}
          </button>
        </form>
        
        <p className="text-center mt-4 text-rss-text-secondary">
          {isLogin ? t('¿No tienes cuenta?') : t('¿Ya tienes cuenta?')}{' '}
          <button onClick={() => { setIsLogin(!isLogin); setError(''); setConfirmPassword(''); }} className="text-primary-600 hover:underline">
            {isLogin ? t('Regístrate') : t('Inicia sesión')}
          </button>
        </p>
      </div>
    </div>
  )
}
