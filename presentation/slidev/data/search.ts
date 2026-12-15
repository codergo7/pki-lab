// Full-text search over the deck, shared by the index slide (<SlideIndex />) and the Ctrl+K overlay (global-top.vue).
// The entries come from vite.config.ts: title, alias, section, slide text, speaker notes, and component/flow/replay text.
import entries from 'virtual:slide-search'

export interface Entry { no: number; title: string; alias: string; section: string; text: string; note: string; extra: string }
export interface Hit { e: Entry; score: number; where: string; snippet: string }

export const norm = (s: string) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')
const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

// Sections run from one `section:` frontmatter to the next; the slides before the first one are "Start".
export const slides: Entry[] = (() => {
  let cur = 'Start'
  return (entries as Entry[]).map((e) => {
    cur = e.section || cur
    return { ...e, section: cur }
  })
})()

const fields = ['title', 'alias', 'text', 'extra', 'note'] as const
const weight = { title: 20, alias: 12, text: 4, extra: 3, note: 2 }
const label = { title: 'title', alias: 'alias', text: 'slide', extra: 'diagram', note: 'notes' }
const prepared = slides.map(e => ({ e, n: Object.fromEntries(fields.map(f => [f, norm(e[f])])) as Record<typeof fields[number], string> }))

const count = (hay: string, t: string) => { let c = 0, i = 0; while ((i = hay.indexOf(t, i)) !== -1 && c < 6) { c++; i += t.length } return c }

// Wrap every term in <mark>, after escaping. Works on the original text by mapping positions found in the normalized text
// (normalizing keeps the length for the Latin letters used here).
export function highlight(text: string, terms: string[]) {
  const n = norm(text)
  if (n.length !== text.length || !terms.length) return esc(text)
  const marks: [number, number][] = []
  for (const t of terms) for (let i = n.indexOf(t); i !== -1; i = n.indexOf(t, i + t.length)) marks.push([i, i + t.length])
  marks.sort((a, b) => a[0] - b[0])
  let out = '', pos = 0
  for (const [a, b] of marks) {
    if (a < pos) continue
    out += esc(text.slice(pos, a)) + '<mark>' + esc(text.slice(a, b)) + '</mark>'
    pos = b
  }
  return out + esc(text.slice(pos))
}

function snippet(text: string, ntext: string, terms: string[]) {
  const at = Math.min(...terms.map(t => ntext.indexOf(t)).filter(i => i >= 0))
  let a = Math.max(0, at - 45), b = Math.min(text.length, at + 115)
  if (a > 0) a = text.indexOf(' ', a) + 1 || a
  if (b < text.length) b = text.lastIndexOf(' ', b) > at ? text.lastIndexOf(' ', b) : b
  return (a > 0 ? '… ' : '') + highlight(text.slice(a, b), terms) + (b < text.length ? ' …' : '')
}

export const termsOf = (q: string) => norm(q).split(/\s+/).filter(Boolean)

// Every term must appear somewhere on the slide. Title and alias hits rank first, then the slide, the diagram, the notes.
export function search(q: string, limit = 50): Hit[] {
  const terms = termsOf(q)
  if (!terms.length) return []
  const hits: Hit[] = []
  for (const { e, n } of prepared) {
    if (e.alias === 'index') continue
    let score = 0
    let ok = true
    for (const t of terms) {
      let s = 0
      for (const f of fields) {
        const c = count(n[f], t)
        if (c) s += weight[f] * (f === 'title' || f === 'alias' ? 1 : Math.min(c, 4)) + (n[f].startsWith(t) || n[f].includes(' ' + t) ? 1 : 0)
      }
      if (!s) { ok = false; break }
      score += s
    }
    if (!ok) continue
    if (terms.every(t => n.title.includes(t))) score += 50
    // The snippet comes from the body field that holds the most terms (the title is shown anyway).
    const body = (['text', 'extra', 'note'] as const).map(f => ({ f, k: terms.filter(t => n[f].includes(t)).length })).sort((x, y) => y.k - x.k)[0]
    hits.push({
      e,
      score,
      where: body.k ? label[body.f] : 'title',
      snippet: body.k ? snippet(e[body.f], n[body.f], terms.filter(t => n[body.f].includes(t))) : '',
    })
  }
  // "31" or "/acme-ports" jumps straight to that slide.
  const direct = slides.find(e => String(e.no) === q.trim() || (e.alias && '/' + e.alias === q.trim()))
  if (direct) hits.unshift({ e: direct, score: 1e6, where: 'slide', snippet: '' })
  return hits.sort((a, b) => b.score - a.score || a.e.no - b.e.no).filter((h, i, all) => all.findIndex(x => x.e.no === h.e.no) === i).slice(0, limit)
}

// Colour of a section, from the five CA colours used everywhere in the deck.
export function sectionColor(section: string) {
  if (/key/i.test(section)) return 'var(--edge)'
  const c = section.trim()[0]
  return ({ '0': 'var(--navy-2)', '1': 'var(--root)', '2': 'var(--k8s)', '3': 'var(--mesh)', '4': 'var(--red)' } as Record<string, string>)[c] ?? 'var(--faint)'
}
