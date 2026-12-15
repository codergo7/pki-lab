<script setup lang="ts">
// Search on every slide: Ctrl+K (or Cmd+K, or "/") opens it, ↑ ↓ pick a slide, Enter jumps, Esc closes.
// With an empty box it lists the parts of the talk. It searches the slide text, the diagram text and the speaker notes
// (see data/search.ts and vite.config.ts). Hidden when exporting or printing.
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useNav } from '@slidev/client'
import { slides, search, sectionColor } from './data/search'

const { go, isPrintMode, currentSlideNo } = useNav()
const open = ref(false)
const q = ref('')
const sel = ref(0)
const input = ref<HTMLInputElement>()
const list = ref<HTMLElement>()

// Empty box: the first slide of each part, so the overlay doubles as a quick table of contents.
const parts = computed(() => slides.filter((e, i) => i === 0 || e.section !== slides[i - 1].section)
  .map(e => ({ e, score: 0, where: 'part', snippet: '' })))
const hits = computed(() => (q.value.trim() ? search(q.value, 30) : parts.value))
watch(q, () => { sel.value = 0 })

function show() {
  open.value = true
  sel.value = 0
  nextTick(() => { input.value?.focus(); input.value?.select() })
}
function close() {
  open.value = false
  input.value?.blur()
}
function jump(no: number) {
  close()
  go(no)
}
function move(d: number) {
  const n = hits.value.length
  if (!n) return
  sel.value = (sel.value + d + n) % n
  nextTick(() => list.value?.querySelector('.sel')?.scrollIntoView({ block: 'nearest' }))
}

function onKey(ev: KeyboardEvent) {
  const t = ev.target as HTMLElement | null
  const typing = !!t && (['INPUT', 'TEXTAREA'].includes(t.tagName) || t.isContentEditable)
  if ((ev.ctrlKey || ev.metaKey) && ev.key.toLowerCase() === 'k') {
    ev.preventDefault()
    ev.stopPropagation()
    open.value ? close() : show()
  }
  else if (ev.key === '/' && !typing && !open.value) {
    ev.preventDefault()
    show()
  }
}
onMounted(() => window.addEventListener('keydown', onKey, true))
onBeforeUnmount(() => window.removeEventListener('keydown', onKey, true))
</script>

<template>
  <template v-if="!isPrintMode">
    <button class="sbtn" title="Search the slides (Ctrl K or /)" @click="show">🔍<span>Ctrl K</span></button>

    <Transition name="sov">
      <div v-if="open" class="sov" @mousedown.self="close">
        <div class="panel" @keydown.down.prevent="move(1)" @keydown.up.prevent="move(-1)" @keydown.esc.prevent="close"
          @keydown.enter.prevent="hits[sel] && jump(hits[sel].e.no)">
          <div class="bar">
            <span>🔍</span>
            <input ref="input" v-model="q" placeholder="Search slides, diagrams and notes… (a number or /alias jumps)" spellcheck="false">
            <kbd>Esc</kbd>
          </div>

          <div ref="list" class="list">
            <div v-if="!hits.length" class="none">No slide contains all of these words. Try fewer words, or a shorter one.</div>
            <div v-else-if="!q.trim()" class="cap">The parts of the talk</div>
            <a v-for="(h, i) in hits" :key="h.e.no" :class="{ sel: i === sel, cur: h.e.no === currentSlideNo }"
              @mouseenter="sel = i" @click="jump(h.e.no)">
              <b :style="{ background: sectionColor(h.e.section) }">{{ h.e.no }}</b>
              <div class="body">
                <div class="t">
                  {{ q.trim() ? h.e.title : h.e.section }}
                  <span v-if="!q.trim()" class="muted"> · {{ h.e.title }}</span>
                  <span v-if="h.e.alias" class="al">/{{ h.e.alias }}</span>
                </div>
                <div v-if="h.snippet" class="sn"><span class="w">{{ h.where }}</span><span v-html="h.snippet" /></div>
                <div v-else-if="q.trim()" class="sn"><span class="w">{{ h.e.section }}</span></div>
              </div>
            </a>
          </div>

          <div class="foot">
            <span><kbd>↑</kbd><kbd>↓</kbd> choose</span><span><kbd>⏎</kbd> go</span><span><kbd>Esc</kbd> close</span>
            <a class="toidx" @click="jump(slides.find(e => e.alias === 'index')?.no ?? 2)">📑 full index</a>
          </div>
        </div>
      </div>
    </Transition>
  </template>
</template>

<style scoped>
.sbtn {
  position: absolute; right: 3.7rem; bottom: 0.9rem; z-index: 30; display: flex; align-items: center; gap: 0.3rem;
  font: 600 0.55rem 'JetBrains Mono', monospace; color: #7a8496; cursor: pointer;
  background: rgba(255, 255, 255, 0.85); border: 1px solid #e0e3ea; border-radius: 6px; padding: 0.12rem 0.4rem;
  opacity: 0.55; transition: opacity 0.2s, color 0.2s, border-color 0.2s;
}
.sbtn:hover { opacity: 1; color: #2459c9; border-color: #2459c9; }

.sov {
  position: absolute; inset: 0; z-index: 100; display: flex; justify-content: center; align-items: flex-start; padding-top: 3.2rem;
  background: rgba(20, 33, 61, 0.45); backdrop-filter: blur(3px);
}
.panel {
  width: 40rem; max-height: 27rem; display: flex; flex-direction: column; overflow: hidden;
  background: #fff; border-radius: 14px; box-shadow: 0 24px 60px rgba(20, 33, 61, 0.35); border: 1px solid #e6eaf2;
}
.bar { display: flex; align-items: center; gap: 0.6rem; padding: 0.7rem 0.9rem; border-bottom: 1px solid #e6eaf2; }
.bar input { flex: 1; border: 0; outline: 0; background: transparent; font: 500 0.95rem 'IBM Plex Sans', sans-serif; color: #1b2433; }
.list { overflow-y: auto; padding: 0.35rem; flex: 1; }
.cap { font: 700 0.55rem 'JetBrains Mono', monospace; text-transform: uppercase; letter-spacing: 0.05em; color: #7a8496; padding: 0.3rem 0.5rem; }
.none { font-size: 0.75rem; color: #4a5568; padding: 1rem; text-align: center; }
.list a {
  display: flex; gap: 0.6rem; align-items: flex-start; padding: 0.4rem 0.5rem; border-radius: 9px; cursor: pointer;
  color: #1b2433 !important; text-decoration: none !important; border: 0 !important;
}
.list a.sel { background: #e3ecfb; }
.list a b {
  flex: 0 0 auto; min-width: 1.6rem; text-align: center; margin-top: 0.05rem; padding: 0.08rem 0.3rem; border-radius: 6px;
  font: 700 0.62rem 'JetBrains Mono', monospace; color: #fff;
}
.list a.cur b { box-shadow: 0 0 0 2px #fff, 0 0 0 3.5px #ffd479; }
.body { min-width: 0; }
.t { font-size: 0.78rem; font-weight: 600; line-height: 1.3; }
.t .muted { font-weight: 400; color: #4a5568; }
.al { margin-left: 0.4rem; font: 500 0.56rem 'JetBrains Mono', monospace; color: #2459c9; }
.sn { font-size: 0.64rem; line-height: 1.4; color: #4a5568; margin-top: 0.1rem; }
.sn .w { font: 700 0.5rem 'JetBrains Mono', monospace; text-transform: uppercase; color: #7a8496; margin-right: 0.4rem; }
.sn :deep(mark) { background: #ffd479; color: inherit; border-radius: 2px; padding: 0 1px; }
.foot { display: flex; gap: 1rem; align-items: center; padding: 0.45rem 0.9rem; border-top: 1px solid #e6eaf2; font-size: 0.58rem; color: #7a8496; }
.foot .toidx { margin-left: auto; cursor: pointer; color: #2459c9 !important; text-decoration: none !important; border: 0 !important; }
kbd { font: 600 0.55rem 'JetBrains Mono', monospace; background: #f3f5f9; border: 1px solid #dde2ec; border-bottom-width: 2px; border-radius: 4px; padding: 0 0.3rem; margin-right: 0.15rem; color: #4a5568; }

.sov-enter-active, .sov-leave-active { transition: opacity 0.18s; }
.sov-enter-active .panel, .sov-leave-active .panel { transition: transform 0.22s cubic-bezier(0.2, 0.7, 0.2, 1); }
.sov-enter-from, .sov-leave-to { opacity: 0; }
.sov-enter-from .panel, .sov-leave-to .panel { transform: translateY(-12px) scale(0.98); }
</style>
