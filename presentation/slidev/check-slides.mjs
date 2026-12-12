// Screenshot every slide at every click, and flag layout problems.
// Usage: start the dev server (npx slidev --port 3031), then:
//   node check-slides.mjs [baseUrl] [outDir] [--last] [--slides=A-B]
//   --last = only the final click of each slide; --slides=4-12 = only those slides (default: all)
// Checks per screenshot: content taller/wider than the slide canvas, elements outside it,
// console errors. Exit code 1 if any problem was found.
import { chromium } from 'playwright-chromium'
import { mkdirSync } from 'node:fs'

const base = process.argv[2] ?? 'http://localhost:3031'
const out = process.argv[3] ?? 'build/shots'
const lastOnly = process.argv.includes('--last')
const range = process.argv.find(a => a.startsWith('--slides='))?.slice(9).split('-').map(Number)
mkdirSync(out, { recursive: true })

const browser = await chromium.launch()
const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 })
const errors = []
const benign = /FloatingVue|Wake Lock/ // dev-server noise, not from the deck
page.on('console', m => { if (m.type() === 'error' && !benign.test(m.text())) errors.push(m.text()) })
page.on('pageerror', e => { if (!benign.test(String(e))) errors.push(String(e)) })

await page.goto(`${base}/1`, { waitUntil: 'networkidle' })
const total = await page.evaluate(() => window.__slidev__?.nav?.total ?? 0)
if (!total) { console.error('cannot read slide count (window.__slidev__)'); process.exit(2) }

const problems = []
const first = range?.[0] ?? 1
const last = Math.min(range?.[1] ?? range?.[0] ?? total, total)
for (let n = first; n <= last; n++) {
  await page.goto(`${base}/${n}`, { waitUntil: 'networkidle' })
  await page.waitForTimeout(400)
  const clicks = await page.evaluate(() => window.__slidev__.nav.clicksTotal)
  const from = lastOnly ? clicks : 0
  for (let k = from; k <= clicks; k++) {
    errors.length = 0
    await page.goto(`${base}/${n}?clicks=${k}`, { waitUntil: 'networkidle' })
    await page.waitForTimeout(k === clicks ? 2600 : 1400) // let the CSS animations finish
    const file = `${out}/s${String(n).padStart(2, '0')}-c${String(k).padStart(2, '0')}.png`
    await page.screenshot({ path: file })
    const bad = await page.evaluate(() => {
      const res = []
      const layout = document.querySelector('.slidev-page-' + window.__slidev__.nav.currentPage + ' .slidev-layout')
        ?? document.querySelector('.slidev-layout')
      if (!layout) return ['no .slidev-layout']
      if (layout.scrollHeight > layout.clientHeight + 2) res.push(`content taller than slide: ${layout.scrollHeight} > ${layout.clientHeight}`)
      if (layout.scrollWidth > layout.clientWidth + 2) res.push(`content wider than slide: ${layout.scrollWidth} > ${layout.clientWidth}`)
      const box = layout.getBoundingClientRect()
      for (const el of layout.querySelectorAll('*')) {
        const r = el.getBoundingClientRect()
        if (!r.width || !r.height) continue
        const st = getComputedStyle(el)
        if (st.visibility === 'hidden' || +st.opacity === 0 || st.position === 'fixed') continue
        if (el.closest('.cover-rings, .slidev-vclick-hidden')) continue
        if (r.bottom > box.bottom + 4 || r.right > box.right + 4) {
          res.push(`outside: <${el.tagName.toLowerCase()} class="${el.className?.baseVal ?? el.className}"> ${Math.round(r.right - box.right)}px right, ${Math.round(r.bottom - box.bottom)}px below`)
          if (res.length > 4) break
        }
      }
      return res
    })
    const all = [...bad, ...errors.map(e => `console: ${e.slice(0, 160)}`)]
    if (all.length) problems.push({ file, all })
    process.stdout.write(all.length ? 'x' : '.')
  }
}
await browser.close()
console.log(`\n${last - first + 1} of ${total} slides checked (${first}-${last}), screenshots in ${out}`)
for (const p of problems) console.log(`${p.file}\n  ${p.all.join('\n  ')}`)
console.log(problems.length ? `${problems.length} screenshot(s) with problems` : 'no layout problems found')
process.exit(problems.length ? 1 : 0)
