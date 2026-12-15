// Search index for the deck: the virtual module "virtual:slide-search" lists every slide with its number,
// title, route alias, section, and the text a viewer can search (Markdown, speaker notes, and the strings of the
// component, flow or replay the slide shows). Slidev drops slide text and notes from `slidev build`, so the index is
// built here, from the same files, and works the same in dev, build and export. It updates when any of them change.
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { parse } from '@slidev/parser'

const ID = 'virtual:slide-search'
const RID = '\0' + ID
const root = dirname(fileURLToPath(import.meta.url))
const WATCH = /slides\.md$|[\\/]components[\\/].+\.vue$|[\\/]data[\\/].+\.ts$/

const decode = (s: string) => s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&').replace(/&nbsp;/g, ' ').replace(/&#39;/g, "'").replace(/&quot;/g, '"').replace(/&#(\d+);/g, (_, n) => String.fromCharCode(+n))
const squash = (s: string) => s.replace(/\s+/g, ' ').trim()
const stripHtml = (s: string) => squash(decode(s.replace(/\{\{[\s\S]*?\}\}/g, ' ').replace(/<[^>]*>/g, ' ')))

// Text of a Markdown slide: no tags, no frontmatter leftovers, no Markdown punctuation.
const mdText = (s: string) => squash(stripHtml(s.replace(/^```.*$/gm, ' ').replace(/^#+\s*/gm, '')).replace(/[*_`|]|-{3,}/g, ' '))

// Human strings inside a source file: string literals with at least two words, plus template text nodes.
function sourceText(src: string) {
  src = src.replace(/<style[\s\S]*?<\/style>/g, '').replace(/^\s*import .*$/gm, '')
  const out: string[] = []
  const lit = /'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)"|`([^`]*)`/g
  for (const m of src.matchAll(lit)) {
    const s = (m[1] ?? m[2] ?? m[3] ?? '').replace(/\\(.)/g, '$1')
    const words = (s.match(/[A-Za-z]{2,}/g) ?? []).length
    const classList = /^[\w\-!:[\]#./ ]+$/.test(s) && !/[A-Z]/.test(s)
    if (words >= 2 && !classList) out.push(stripHtml(s))
  }
  const tpl = src.match(/<template>([\s\S]*)<\/template>/)
  if (tpl) out.push(stripHtml(tpl[1].replace(/<[^>]*>/g, '\n')))
  return squash(out.join(' · '))
}

// One entry of a `name: { … }` block in data/*.ts (top-level keys are indented by two spaces).
function block(file: string, name: string) {
  const src = readFileSync(resolve(root, 'data', file), 'utf8')
  const m = src.match(new RegExp(`^  ${name}: \\{[\\s\\S]*?(?=^  [a-z0-9]+: \\{|^\\})`, 'm'))
  return m ? sourceText(m[0]) : ''
}

function extras(content: string) {
  const parts: string[] = []
  for (const m of content.matchAll(/<([A-Z][A-Za-z]+)([^>]*)>/g)) {
    const [, name, attrs] = m
    if (name === 'Link') continue
    const flow = attrs.match(/flow="(\w+)"/)?.[1]
    const replay = attrs.match(/replay="(\w+)"/)?.[1]
    if (flow) parts.push(block('flows.ts', flow))
    if (replay) parts.push(block('replays.ts', replay))
    if (!flow && !replay) {
      try { parts.push(sourceText(readFileSync(resolve(root, 'components', `${name}.vue`), 'utf8'))) }
      catch { /* a built-in component */ }
    }
  }
  return squash(parts.join(' · '))
}

async function build() {
  const md = await parse(readFileSync(resolve(root, 'slides.md'), 'utf8'), resolve(root, 'slides.md'))
  return md.slides.map((s) => {
    const fm = s.frontmatter ?? {}
    const h1 = s.content.match(/<h1[^>]*>([\s\S]*?)<\/h1>/)?.[1]
    const title = stripHtml((s.index === 0 && h1) || s.title || h1 || '') || `Slide ${s.index + 1}`
    return {
      no: s.index + 1,
      title,
      alias: fm.routeAlias ?? '',
      section: fm.section ?? '',
      text: mdText(s.content),
      note: squash((s.note ?? '').replace(/\[click(:\d+)?\]/g, ' ')),
      extra: extras(s.content),
    }
  })
}

export async function buildIndex() { return build() }

export default {
  plugins: [{
    name: 'pki-lab:slide-search',
    resolveId: (id: string) => (id === ID ? RID : undefined),
    async load(id: string) {
      if (id !== RID) return
      return `export default ${JSON.stringify(await build())}`
    },
    handleHotUpdate({ file, server }: any) {
      if (!WATCH.test(file)) return
      const mod = server.moduleGraph.getModuleById(RID)
      if (mod) server.reloadModule(mod)
    },
  }],
}
