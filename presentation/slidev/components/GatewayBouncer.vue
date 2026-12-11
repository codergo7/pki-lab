<script setup lang="ts">
// The gateway as a bouncer: five callers, two checks (issuer, then name). The slide needs `clicks: 6`.
//  1..5 one caller each   6 delete the -cacert Secret: the gateway falls back to ca.crt = Root R1
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const rows = computed(() => {
  const fallback = s.value >= 6
  return [
    { at: 1, who: 'no client cert', ca: '—', cls: 'none', ca1: null, n2: null, res: 'certificate required', ok: false },
    { at: 2, who: 'app/client (mesh)', ca: 'Mesh G1', cls: 'mesh', ca1: fallback, n2: fallback ? false : null, res: fallback ? 'certificate unknown' : 'unknown ca', ok: false },
    { at: 3, who: 'lb.pki.lab', ca: 'Kubernetes CA', cls: 'k8s', ca1: fallback, n2: fallback ? true : null, res: fallback ? '200 ⚠' : 'unknown ca', ok: fallback, warn: fallback },
    { at: 4, who: 'other.pki.lab', ca: 'Internal CA', cls: 'int', ca1: true, n2: false, res: 'certificate unknown', ok: false },
    { at: 5, who: 'lb.pki.lab', ca: 'Internal CA', cls: 'int', ca1: true, n2: true, res: '200', ok: true },
  ]
})
const mark = (v: boolean | null) => (v === null ? '·' : v ? '✔' : '✘')
</script>

<template>
  <div class="gb">
    <div class="head">
      <div>caller</div><div>issuer</div>
      <div class="chk">① issuer trusted?<small class="mono">{{ s >= 6 ? 'ca.crt = Root R1' : 'gw-pki-lab-tls-cacert = Internal CA' }}</small></div>
      <div class="chk">② name allowed?<small class="mono">subjectAltNames</small></div>
      <div>result</div>
    </div>
    <div v-for="r in rows" :key="r.at" class="row" :class="{ on: s >= r.at, now: s === r.at, flip: s >= 6 && (r.at === 2 || r.at === 3) }">
      <div class="who">{{ r.who }}</div>
      <div><span class="chip" :class="r.cls">{{ r.ca }}</span></div>
      <div class="m" :class="r.ca1 === null ? 'n' : r.ca1 ? 'y' : 'x'">{{ r.at === 1 ? '✘ nothing to check' : mark(r.ca1 ?? false) }}</div>
      <div class="m" :class="r.n2 === null ? 'n' : r.n2 ? 'y' : 'x'">{{ mark(r.n2) }}</div>
      <div><span class="stamp" :class="r.warn ? 'warn' : r.ok ? 'ok' : 'bad'">{{ r.res }}</span></div>
    </div>
    <div class="foot" :class="{ on: s >= 6, pre: s >= 5 && s < 6 }">
      <template v-if="s >= 6">
        <span class="stamp warn">LESSON</span>
        Delete <span class="mono">gw-pki-lab-tls-cacert</span> and Envoy quietly uses <span class="mono">ca.crt</span> from the cert Secret: the <b>root</b>.
        Now any CA under R1 with an allowed name gets in. Only the name list still stands.
      </template>
      <template v-else>Two locks: the right <b>issuer</b> and the right <b>name</b>. Both must say yes.</template>
    </div>
  </div>
</template>

<style scoped>
.gb { margin-top: 0.5rem; }
.head, .row { display: grid; grid-template-columns: 9rem 8rem 1fr 0.7fr 11.5rem; align-items: center; gap: 0.5rem; }
.head { font: 700 0.6rem 'JetBrains Mono', monospace; color: var(--faint); padding: 0 0.7rem 0.3rem; text-transform: uppercase; letter-spacing: 0.04em; }
.chk small { display: block; text-transform: none; letter-spacing: 0; font-size: 0.5rem; color: var(--muted); transition: color 0.4s; }
.row { background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.35rem 0.7rem; margin-bottom: 0.35rem;
  opacity: 0; transform: translateY(14px) scale(0.98); transition: all 0.45s cubic-bezier(0.2, 0.8, 0.2, 1.2); }
.row.on { opacity: 1; transform: none; }
.row.now { box-shadow: 0 0 0 2px var(--navy), 0 14px 28px -18px rgba(20,33,61,.6); }
.row.flip { animation: flip 0.8s; box-shadow: 0 0 0 2px var(--orange); }
@keyframes flip { 0% { transform: rotateX(0); } 50% { transform: rotateX(90deg); } 100% { transform: rotateX(0); } }
.who { font-weight: 800; color: var(--navy); font-size: 0.78rem; }
.chip.none { background: var(--paper); color: var(--faint); }
.m { font-weight: 800; font-size: 0.9rem; }
.m.y { color: var(--green); } .m.x { color: var(--red); } .m.n { color: var(--line); }
.row .stamp { font-size: 0.62rem; white-space: nowrap; }
.foot { margin-top: 0.5rem; font-size: 0.74rem; padding: 0.5rem 0.9rem; border-radius: 12px; background: var(--paper); color: var(--ink); transition: all 0.5s; }
.foot.on { background: var(--orange-soft); }
.foot .stamp { margin-right: 0.4rem; }
</style>
