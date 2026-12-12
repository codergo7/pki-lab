<script setup lang="ts">
// A generic "who holds which key, who sends what" flow. Usage: <FlowStage flow="keymap" />
// The flows are in ../data/flows.ts. One step per click: the slide needs `clicks: <number of steps>`.
// Solid chip = secret (private key, session key). Outlined chip = public. One colour per key owner.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'
import { flows } from '../data/flows'

const props = defineProps<{ flow: string }>()
const { $clicks } = useSlideContext()
const f = computed(() => flows[props.flow])
const s = computed(() => Math.min($clicks.value, f.value.steps.length))
const step = computed(() => (s.value >= 1 ? f.value.steps[s.value - 1] : null))

const x = (id: string) => {
  const i = f.value.actors.findIndex(a => a.id === id)
  return `${((i + 0.5) / f.value.actors.length) * 100}%`
}
const held = (id: string) => f.value.holds.filter(h => h.who === id && s.value >= h.from && s.value <= (h.to ?? 99))
</script>

<template>
  <div class="fs" :style="{ '--n': f.actors.length }">
    <div class="row heads">
      <div v-for="a in f.actors" :key="a.id" class="head" :class="{ evil: a.evil, on: step?.moves?.some(m => m.from === a.id || m.to === a.id) }">
        <span class="ic">{{ a.ic }}</span><b>{{ a.name }}</b>
      </div>
    </div>

    <div class="wire">
      <i v-for="a in f.actors" :key="a.id" class="post" :style="{ left: x(a.id) }" />
      <template v-for="(m, i) in step?.moves ?? []" :key="`${s}-${i}`">
        <div class="line" :style="{ top: `${1.15 + i * 1.75}rem`, left: `min(${x(m.from)}, ${x(m.to)})`, right: `calc(100% - max(${x(m.from)}, ${x(m.to)}))` }" />
        <div class="tok" :class="m.kind" :style="{ '--a': x(m.from), '--b': x(m.to), top: `${0.35 + i * 1.75}rem`, animationDelay: `${i * 0.6}s` }">{{ m.text }}</div>
      </template>
    </div>

    <div class="row hands">
      <div v-for="a in f.actors" :key="a.id" class="hand" :class="{ evil: a.evil }">
        <TransitionGroup name="pop">
          <div v-for="h in held(a.id)" :key="h.text" class="chip2" :class="[h.kind, { secret: h.secret, fresh: h.from === s }]">{{ h.text }}</div>
        </TransitionGroup>
      </div>
    </div>

    <div class="say" :class="step?.mood">
      <Transition name="pop" mode="out-in">
        <div v-if="step" :key="s" class="in">
          <span class="num">{{ s }}</span>
          <div><b>{{ step.title }}</b><p>{{ step.text }}</p></div>
        </div>
        <div v-else key="0" class="in idle">
          <p>{{ f.intro }}</p>
          <span class="chip2 srv secret">🔑 solid = secret</span><span class="chip2 srv">🔓 outline = public</span>
        </div>
      </Transition>
    </div>
  </div>
</template>

<style scoped>
.fs { display: flex; flex-direction: column; gap: 0.35rem; }
.row { display: grid; grid-template-columns: repeat(var(--n), 1fr); }
.row > * { margin: 0 0.5rem; }
.head { display: flex; align-items: center; justify-content: center; gap: 0.5rem; background: #fff; border: 2px solid var(--navy); border-radius: 12px; padding: 0.3rem 0.5rem; font-size: 0.86rem; color: var(--navy); transition: box-shadow 0.4s; }
.head .ic { font-size: 1.5rem; line-height: 1; }
.head.on { box-shadow: 0 0 0 4px rgba(36, 89, 201, 0.18); }
.head.evil { border-color: var(--red); border-style: dashed; }
.wire { position: relative; height: 4.1rem; }
.post { position: absolute; top: 0; bottom: 0; border-left: 2px dotted var(--line); }
.line { position: absolute; border-top: 2px dashed var(--faint); opacity: 0.5; }
.tok { position: absolute; left: var(--b); transform: translateX(-50%); white-space: nowrap; font: 700 0.68rem 'JetBrains Mono', monospace; padding: 0.22rem 0.6rem; border-radius: 8px; background: #fff; border: 2px solid var(--navy); color: var(--navy);
  box-shadow: 0 8px 18px -10px rgba(20, 33, 61, 0.6); animation: go 1.4s cubic-bezier(0.45, 0, 0.2, 1) backwards; }
@keyframes go { from { left: var(--a); opacity: 0; } 15% { opacity: 1; } to { left: var(--b); } }
.hand { min-height: 10.4rem; display: flex; flex-direction: column; gap: 0.28rem; align-items: stretch; background: rgba(255, 255, 255, 0.55); border: 1px solid var(--card-line); border-radius: 12px; padding: 0.4rem; }
.hand.evil { background: rgba(251, 227, 225, 0.35); }
.chip2 { --k: var(--navy); font: 700 0.69rem/1.35 'JetBrains Mono', monospace; text-align: center; border-radius: 7px; padding: 0.2rem 0.4rem; border: 1.5px solid var(--k); color: var(--k); background: #fff; }
.adm { --k: var(--edge); } .srv { --k: var(--blue); } .ca { --k: var(--root); } .ses { --k: var(--mesh); } .evil2 { --k: var(--red); }
.ok { --k: var(--green); } .no { --k: var(--red); } .data { --k: var(--muted); }
.chip2.secret, .chip2.ok, .chip2.no { background: var(--k); color: #fff; }
.chip2.fresh { box-shadow: 0 0 0 3px #ffd479; }
.tok.adm { color: var(--edge); border-color: var(--edge); } .tok.srv { color: var(--blue); border-color: var(--blue); }
.tok.ca { color: var(--root); border-color: var(--root); } .tok.ses { color: var(--mesh); border-color: var(--mesh); }
.tok.enc { background: var(--navy); color: #fff; } .tok.bad { background: var(--red); border-color: var(--red); color: #fff; }
.say { min-height: 5.1rem; border-radius: 12px; background: var(--navy); color: #e8ecf5; padding: 0.6rem 0.9rem; margin: 0.15rem 0.5rem 0; display: flex; align-items: center; transition: background 0.4s; }
.say.bad { background: #7d221b; } .say.good { background: #14603f; }
.in { display: flex; gap: 0.9rem; align-items: center; }
.in b { font-size: 0.98rem; color: #ffd479; }
.in p { margin: 0.1rem 0 0; font-size: 0.8rem; line-height: 1.45; }
.num { flex: none; width: 2rem; height: 2rem; border-radius: 99px; display: grid; place-items: center; background: #ffd479; color: var(--navy); font-weight: 800; }
</style>
