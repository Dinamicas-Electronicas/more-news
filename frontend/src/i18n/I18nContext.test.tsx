// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import { describe, expect, it, beforeEach } from 'vitest'
import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { I18nProvider, useI18n } from './I18nContext'

function Demo() {
  const { t, lang, setLang } = useI18n()
  return (
    <div>
      <span data-testid="lang">{lang}</span>
      <span data-testid="title">{t('Resumen de inteligencia')}</span>
      <span data-testid="interpolated">{t('{{count}} países con noticias', { count: 185 })}</span>
      <button onClick={() => setLang('en')}>en</button>
      <button onClick={() => setLang('es')}>es</button>
    </div>
  )
}

describe('I18nProvider', () => {
  beforeEach(() => {
    window.localStorage.clear()
    window.localStorage.setItem('morenews_lang', 'es')
  })

  it('muestra el español como idioma fuente por defecto', () => {
    render(
      <I18nProvider>
        <Demo />
      </I18nProvider>,
    )
    expect(screen.getByTestId('lang')).toHaveTextContent('es')
    expect(screen.getByTestId('title')).toHaveTextContent('Resumen de inteligencia')
    expect(screen.getByTestId('interpolated')).toHaveTextContent('185 países con noticias')
  })

  it('cambia al inglés y traduce, incluida la interpolación', async () => {
    const user = userEvent.setup()
    render(
      <I18nProvider>
        <Demo />
      </I18nProvider>,
    )
    await user.click(screen.getByText('en'))
    expect(screen.getByTestId('lang')).toHaveTextContent('en')
    expect(screen.getByTestId('title')).toHaveTextContent('Intelligence Overview')
    expect(screen.getByTestId('interpolated')).toHaveTextContent('185 countries with news')
  })
})
