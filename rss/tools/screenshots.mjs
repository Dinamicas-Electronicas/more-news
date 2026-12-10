// Genera las capturas de la ficha de la App Center desde la aplicación real.
//
// Uso (necesita Chrome/Chromium y el preview-server.py del frontend):
//
//   node rss/tools/screenshots.mjs --base http://127.0.0.1:5178 \
//        --email admin@example.com --password '...' --out rss/screenshots
//
// Requiere `npm i puppeteer-core` en el directorio donde se ejecute.
//
// SPDX-License-Identifier: MIT
import fs from 'node:fs/promises'
import path from 'node:path'
import puppeteer from 'puppeteer-core'

const args = new Map()
const argv = process.argv.slice(2)
for (let i = 0; i < argv.length; i++) {
  if (argv[i].startsWith('--')) args.set(argv[i].slice(2), argv[i + 1] ?? '')
}

const base = (args.get('base') || 'http://127.0.0.1:5178').replace(/\/$/, '')
const email = args.get('email')
const password = args.get('password')
const outDir = args.get('out') || 'screenshots'
const chrome =
  args.get('chrome') ||
  process.env.CHROME_PATH ||
  '/usr/bin/google-chrome'

if (!email || !password) {
  console.error('faltan --email y --password')
  process.exit(2)
}

// Rutas capturadas (la primera es la principal de la ficha).
const pages = [
  { file: 'more-news-01-monitor.png', path: '/overview', wait: 'main' },
  { file: 'more-news-02-mapa.png', path: '/map', wait: 'svg path' },
  { file: 'more-news-03-busqueda.png', path: '/search?q=china', wait: 'article, a[href^="/news"]' },
  { file: 'more-news-04-sistema.png', path: '/admin/workers', wait: 'table, .panel' },
]

const browser = await puppeteer.launch({
  executablePath: chrome,
  headless: 'new',
  args: ['--no-sandbox', '--disable-gpu', '--hide-scrollbars', '--lang=es-ES'],
  defaultViewport: { width: 1600, height: 900, deviceScaleFactor: 1 },
})

try {
  const page = await browser.newPage()
  await page.goto(`${base}/login`, { waitUntil: 'domcontentloaded' })

  // Login por API y sesión en localStorage (igual que hace la SPA).
  const session = await page.evaluate(async (mail, pass) => {
    const res = await fetch('/api/auth/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: mail, password: pass }),
    })
    if (!res.ok) return { error: await res.text() }
    return res.json()
  }, email, password)

  if (session.error) {
    console.error('login fallido:', session.error)
    process.exit(1)
  }

  await page.evaluate((data) => {
    localStorage.setItem('token', data.token)
    localStorage.setItem('user', JSON.stringify(data.user))
  }, session)

  await fs.mkdir(outDir, { recursive: true })

  for (const shot of pages) {
    await page.goto(`${base}${shot.path}`, { waitUntil: 'networkidle2', timeout: 60000 })
    await page.waitForSelector(shot.wait, { timeout: 20000 }).catch(() => {})
    // Deja que se pinten los datos y las animaciones.
    await new Promise((r) => setTimeout(r, 2500))
    const file = path.join(outDir, shot.file)
    await page.screenshot({ path: file, type: 'png' })
    console.log('captura:', file)
  }
} finally {
  await browser.close()
}
