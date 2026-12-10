// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

import common from './common'
import navigation from './navigation'
import overview from './overview'
import monitor from './monitor'
import sources from './sources'
import news from './news'
import search from './search'
import stats from './stats'
import entities from './entities'
import alerts from './alerts'
import noticiario from './noticiario'
import account from './account'
import admin from './admin'

/**
 * Catálogo completo de traducciones al inglés.
 * La clave es siempre el texto fuente en español.
 */
export const en: Record<string, string> = {
  ...common,
  ...navigation,
  ...overview,
  ...monitor,
  ...sources,
  ...news,
  ...search,
  ...stats,
  ...entities,
  ...alerts,
  ...noticiario,
  ...account,
  ...admin,
}

export default en
