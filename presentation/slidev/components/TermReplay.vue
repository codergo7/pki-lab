<script setup lang="ts">
// A terminal that replays a demo script, click by click (every live demo has one replay slide).
// lines: [click, kind, text]. kind: step | cmd | why | info | pass | fail | err | ok | dim
// The lines of the newest click type in one after the other; older lines stay, the box scrolls.
// The text is real output from the lab's scripts (doc/0x-*.md has the full runs).
// Either pass `lines`, or `replay` = a key of data/replays.ts (easier: no quoting inside slides.md).
import { computed, ref, watch, nextTick, onMounted } from 'vue'
import { useSlideContext } from '@slidev/client'
import { replays } from '../data/replays'

const props = withDefaults(defineProps<{
  lines?: [number, string, string][]
  replay?: string
  title?: string
  height?: string
}>(), { title: 'make demo', height: '19rem' })

const { $clicks } = useSlideContext()
const all = computed(() => props.lines ?? replays[props.replay ?? '']?.lines ?? [])
const title = computed(() => (props.replay && props.title === 'make demo' ? replays[props.replay]?.title : props.title) ?? props.title)
const shown = computed(() => all.value.filter(l => l[0] <= $clicks.value))
const newest = computed(() => Math.max(0, ...shown.value.map(l => l[0])))
const body = ref<HTMLElement | null>(null)
// follow the newest line; also on mount (opening a slide at its last click, presenter view, export)
watch(() => shown.value.length, async () => {
  await nextTick()
  if (body.value) body.value.scrollTo({ top: body.value.scrollHeight, behavior: 'smooth' })
}, { immediate: true })
onMounted(() => setTimeout(() => body.value?.scrollTo({ top: body.value.scrollHeight }), 50))
function delay(i: number, at: number) {
  if (at !== newest.value) return '0s'
  const first = shown.value.findIndex(l => l[0] === at)
  return `${(i - first) * 0.16}s`
}
const prefix: Record<string, string> = { pass: '✔ PASS ', fail: '✘ FAIL ', cmd: '$ ', why: 'Why: ' }
</script>

<template>
  <div class="term">
    <div class="bar">
      <span class="d r" /><span class="d y" /><span class="d g" />
      <span class="t">{{ title }}</span>
    </div>
    <div ref="body" class="body" :style="{ height }">
      <div v-for="(l, i) in shown" :key="i" class="ln" :class="[l[1], { fresh: l[0] === newest && newest > 0 }]"
           :style="{ animationDelay: delay(i, l[0]) }">
        <span class="pre">{{ prefix[l[1]] ?? '' }}</span><span v-html="l[2]" />
      </div>
      <div class="cursor" />
    </div>
  </div>
</template>

<style scoped>
.term {
  background: #0f1729; border-radius: 12px; overflow: hidden;
  box-shadow: 0 22px 50px -22px rgba(15, 23, 41, 0.75), 0 0 0 1px rgba(255, 255, 255, 0.06);
}
.bar { display: flex; align-items: center; gap: 6px; padding: 0.45rem 0.7rem; background: #1a2440; }
.d { width: 10px; height: 10px; border-radius: 99px; }
.d.r { background: #ff5f57; } .d.y { background: #febc2e; } .d.g { background: #28c840; }
.t { margin-left: 0.6rem; font: 600 0.62rem 'JetBrains Mono', monospace; color: #8fa0c4; }
.body { padding: 0.55rem 0.85rem 0.8rem; overflow-y: auto; scrollbar-width: none; }
.body::-webkit-scrollbar { display: none; }
.ln { font: 0.62rem/1.55 'JetBrains Mono', monospace; color: #c9d3e6; white-space: pre-wrap; }
.ln.fresh { opacity: 0; animation: type 0.35s ease forwards; }
@keyframes type { from { opacity: 0; transform: translateX(-6px); clip-path: inset(0 100% 0 0); } to { opacity: 1; transform: none; clip-path: inset(0 0 0 0); } }
.ln.step { color: #67d4f5; font-weight: 700; margin-top: 0.35rem; }
.ln.cmd { color: #f5d76e; }
.ln.why { color: #e08bf0; }
.ln.info { color: #c9d3e6; }
.ln.dim { color: #7283a6; }
.ln.pass .pre, .ln.ok { color: #4ade80; }
.ln.pass { color: #d7f5e2; }
.ln.fail, .ln.err { color: #ff8a80; }
.ln.fail .pre { font-weight: 700; }
.ln :deep(b) { color: #fff; }
.ln :deep(.r) { color: #ff8a80; } .ln :deep(.g) { color: #4ade80; } .ln :deep(.y) { color: #f5d76e; }
.cursor { width: 7px; height: 12px; background: #c9d3e6; margin-top: 2px; animation: blink 1s steps(1) infinite; }
@keyframes blink { 50% { opacity: 0; } }
</style>
