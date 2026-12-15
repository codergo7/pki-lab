<script setup lang="ts">
// The index slide: every slide of the deck, grouped by part, built from slides.md (so it never goes stale).
// Click a title to jump. Type in the box to filter by any word on the slide, in its diagram, or in its notes.
import { computed, ref } from 'vue'
import { useNav } from '@slidev/client'
import { slides, search, sectionColor, termsOf, highlight } from '../data/search'

const { go } = useNav()
const q = ref('')

const groups = computed(() => {
  const out: { name: string; color: string; items: typeof slides }[] = []
  for (const e of slides) {
    if (e.alias === 'index') continue
    if (!out.length || out[out.length - 1].name !== e.section) out.push({ name: e.section, color: sectionColor(e.section), items: [] })
    out[out.length - 1].items.push(e)
  }
  return out
})

const hits = computed(() => search(q.value))
const matched = computed(() => new Set(hits.value.map(h => h.e.no)))
const terms = computed(() => termsOf(q.value))
const active = computed(() => terms.value.length > 0)
const label = (t: string) => (active.value ? highlight(t, terms.value) : t.replace(/&/g, '&amp;').replace(/</g, '&lt;'))

function enter() {
  if (hits.value.length) go(hits.value[0].e.no)
}
</script>

<template>
  <div class="sidx">
    <div class="head">
      <div>
        <div class="kicker">Index</div>
        <h1>Everything in this talk</h1>
      </div>
      <label class="box" :class="{ on: active }">
        <span class="ic">🔍</span>
        <input v-model="q" placeholder="Filter: port 80, CSR, SPIFFE, expired…" spellcheck="false" @keydown.enter="enter" @keydown.esc="q = ''">
        <span v-if="active" class="cnt">{{ hits.length }} {{ hits.length === 1 ? 'slide' : 'slides' }}<template v-if="hits.length"> · ⏎ {{ hits[0].e.no }}</template></span>
        <span v-else class="kbd">Ctrl K anywhere</span>
      </label>
    </div>

    <div class="cols">
      <section v-for="(g, gi) in groups" :key="g.name" :style="{ '--c': g.color, animationDelay: `${gi * 70}ms` }"
        :class="{ dim: active && !g.items.some(e => matched.has(e.no)) }">
        <h4>{{ g.name }}</h4>
        <a v-for="e in g.items" :key="e.no" :class="{ dim: active && !matched.has(e.no), hit: active && matched.has(e.no) }"
          :title="e.alias ? `/${e.alias}` : `slide ${e.no}`" @click="go(e.no)">
          <b>{{ e.no }}</b><span v-html="label(e.title)" />
        </a>
      </section>
    </div>

    <div class="foot">
      Click a title to jump · <span class="mono">Ctrl K</span> or <span class="mono">/</span> on any slide searches the text, the diagrams and the speaker notes ·
      the alias <span class="mono">/index</span> comes back here
    </div>
  </div>
</template>

<style scoped>
.sidx { display: flex; flex-direction: column; height: 100%; }
.head { display: flex; align-items: flex-end; justify-content: space-between; gap: 1rem; margin-bottom: 0.7rem; }
.head h1 { margin: 0 !important; }
.box {
  display: flex; align-items: center; gap: 0.45rem; width: 23rem; padding: 0.35rem 0.6rem; margin-bottom: 0.2rem;
  background: #fff; border: 1.5px solid var(--card-line); border-radius: 10px; box-shadow: 0 2px 10px rgba(20, 33, 61, 0.06);
  transition: border-color 0.2s, box-shadow 0.2s; cursor: text;
}
.box.on, .box:focus-within { border-color: var(--blue); box-shadow: 0 0 0 3px var(--blue-soft); }
.box .ic { font-size: 0.8rem; }
.box input { flex: 1; min-width: 0; border: 0; outline: 0; background: transparent; font: 500 0.78rem 'IBM Plex Sans', sans-serif; color: var(--ink); }
.box .cnt, .box .kbd { font: 600 0.58rem 'JetBrains Mono', monospace; color: var(--faint); white-space: nowrap; }
.box .cnt { color: var(--blue); }

.cols { columns: 4; column-gap: 0.9rem; flex: 1; }
section {
  break-inside: avoid; margin-bottom: 0.55rem; padding-left: 0.45rem; border-left: 3px solid var(--c);
  animation: rise 0.5s cubic-bezier(0.2, 0.7, 0.2, 1) both; transition: opacity 0.25s;
}
section.dim { opacity: 0.35; }
h4 { margin: 0 0 0.15rem !important; font: 700 0.62rem 'JetBrains Mono', monospace !important; color: var(--c) !important; text-transform: uppercase; letter-spacing: 0.04em; }
a {
  display: flex; gap: 0.35rem; padding: 0.05rem 0.25rem; margin-left: -0.25rem; border-radius: 4px; cursor: pointer;
  font-size: 0.6rem; line-height: 1.25; color: var(--ink) !important; text-decoration: none !important; border: 0 !important;
  transition: background 0.15s, opacity 0.25s;
}
a b { flex: 0 0 1.1rem; text-align: right; font: 700 0.56rem/1.45 'JetBrains Mono', monospace; color: var(--c); }
a:hover { background: var(--blue-soft); }
a.dim { opacity: 0.3; }
a.hit { background: #fff7d6; }
a :deep(mark) { background: #ffd479; color: inherit; border-radius: 2px; padding: 0 1px; }
.foot { font-size: 0.58rem; color: var(--faint); }
.foot .mono { color: var(--muted); }
@keyframes rise { from { opacity: 0; transform: translateY(8px); } }
</style>
