<script setup lang="ts">
// STRICT mTLS at the sidecar of app/web. The slide needs `clicks: 5`.
//  1 mesh client (SPIFFE cert) → 200 + XFCC   2 legacy pod, plain text → reset
//  3 forged SPIFFE cert from the Internal CA → 200 (finding: anchor = Root R1)
//  4 narrow the anchor to Mesh G1 → unknown ca   5 the rule
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const callers = [
  { at: 1, who: 'app/client', sub: 'spiffe://pki.lab/ns/app/sa/client', ca: 'Mesh G1', cls: 'mesh', res: '200', ok: true },
  { at: 2, who: 'legacy/curl', sub: 'no sidecar, plain HTTP', ca: '—', cls: 'none', res: 'reset', ok: false },
  { at: 3, who: 'attacker', sub: 'spiffe://pki.lab/ns/app/sa/client', ca: 'Internal CA', cls: 'int', res: '200', ok: false, finding: true },
]
const forgedRes = computed(() => (s.value >= 4 ? 'unknown ca' : '200'))
</script>

<template>
  <div class="sg">
    <div class="lanes">
      <div v-for="c in callers" :key="c.at" class="lane" :class="{ on: s >= c.at, now: s === c.at || (c.finding && s === 4) }">
        <div class="caller">
          <div class="who">{{ c.who }}</div>
          <div class="sub mono">{{ c.sub }}</div>
          <span class="chip" :class="c.cls">{{ c.ca }}</span>
        </div>
        <div class="track">
          <span class="pkt" :class="[c.cls, { bounce: !c.ok && !c.finding, bounce2: c.finding && s >= 4 }]" />
        </div>
        <div class="res" :class="c.finding ? (s >= 4 ? 'ok' : 'bad') : (c.ok ? 'ok' : 'okb')">
          <template v-if="c.finding">
            <span class="stamp" :class="s >= 4 ? 'ok' : 'bad'">{{ forgedRes }}</span>
            <div class="note">{{ s >= 4 ? 'fixed' : 'FINDING' }}</div>
          </template>
          <template v-else>
            <span class="stamp" :class="c.ok ? 'ok' : 'ok'">{{ c.res }}</span>
            <div class="note">{{ c.ok ? 'XFCC: …/sa/client' : 'STRICT works' }}</div>
          </template>
        </div>
      </div>
    </div>
    <div class="gate">
      <div class="pod">
        <div class="side">
          <div class="nm">sidecar</div>
          <div class="anch" :class="{ narrow: s >= 4 }">
            <div class="lbl">trusts</div>
            <div class="val">{{ s >= 4 ? 'Mesh G1 only' : 'Root R1 (everything)' }}</div>
          </div>
          <div class="pa mono">PeerAuthentication STRICT</div>
        </div>
        <div class="app">web</div>
      </div>
    </div>
    <div class="rule" :class="{ on: s >= 5 }">
      <b>Identity = name + issuer.</b> The SPIFFE name is only true if the <i>right</i> CA signed it.
      Trust the narrowest anchor that works: here, the Mesh intermediate, not the root.
    </div>
  </div>
</template>

<style scoped>
.sg { display: grid; grid-template-columns: 1fr 13rem; grid-template-rows: auto auto; gap: 0.8rem 1rem; margin-top: 0.4rem; }
.lanes { display: flex; flex-direction: column; gap: 0.55rem; }
.lane { display: grid; grid-template-columns: 13.5rem 1fr 8.5rem; align-items: center; gap: 0.6rem; background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.45rem 0.6rem;
  opacity: 0; transform: translateX(-24px); transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1.2); }
.lane.on { opacity: 1; transform: none; }
.lane.now { box-shadow: 0 0 0 2px var(--navy), 0 14px 28px -18px rgba(20,33,61,.6); }
.who { font-weight: 800; color: var(--navy); font-size: 0.8rem; }
.sub { font-size: 0.52rem; color: var(--muted); margin: 0.1rem 0 0.2rem; }
.chip.none { background: var(--paper); color: var(--faint); }
.track { position: relative; height: 4px; background: repeating-linear-gradient(90deg, var(--line) 0 6px, transparent 6px 12px); border-radius: 2px; }
.pkt { position: absolute; top: -6px; left: 0; width: 16px; height: 16px; border-radius: 4px; background: var(--faint); opacity: 0; }
.pkt.mesh { background: var(--mesh); } .pkt.int { background: var(--int); }
.lane.on .pkt { animation: go 1.6s ease-in-out infinite; }
.lane.on .pkt.bounce, .lane.on .pkt.bounce2 { animation: bounce 1.6s ease-in-out infinite; }
@keyframes go { 0% { left: 0; opacity: 0; } 10% { opacity: 1; } 85% { opacity: 1; } 100% { left: calc(100% - 16px); opacity: 0; } }
@keyframes bounce { 0% { left: 0; opacity: 0; } 10% { opacity: 1; } 55% { left: calc(100% - 16px); transform: rotate(0); } 70% { background: var(--red); transform: rotate(45deg); } 100% { left: 40%; opacity: 0; transform: rotate(90deg); } }
.res { text-align: center; }
.res .stamp { font-size: 0.78rem; white-space: nowrap; }
.note { font: 600 0.5rem 'JetBrains Mono', monospace; color: var(--faint); margin-top: 0.15rem; }
.res.bad .note { color: var(--red); } .res.ok .note { color: var(--green); }
.gate { display: flex; align-items: stretch; }
.pod { flex: 1; border: 2px solid var(--navy); border-radius: 14px; padding: 0.5rem; display: grid; grid-template-rows: 1fr auto; gap: 0.4rem; background: #fff; }
.side { background: var(--mesh-soft); border-radius: 10px; padding: 0.5rem; text-align: center; }
.nm { font: 700 0.62rem 'JetBrains Mono', monospace; color: var(--mesh); }
.anch { margin: 0.4rem 0; background: #fff; border-radius: 8px; padding: 0.35rem; border: 2px solid var(--root); transition: all 0.6s; }
.anch.narrow { border-color: var(--mesh); transform: scale(1.06); box-shadow: 0 0 0 6px rgba(109,63,209,0.15); }
.lbl { font: 600 0.5rem 'JetBrains Mono', monospace; color: var(--faint); }
.val { font-weight: 800; font-size: 0.72rem; color: var(--root); transition: color 0.6s; }
.anch.narrow .val { color: var(--mesh); }
.pa { font-size: 0.5rem; color: var(--mesh); }
.app { text-align: center; font-weight: 800; color: var(--navy); background: var(--paper); border-radius: 8px; padding: 0.3rem; }
.rule { grid-column: 1 / -1; font-size: 0.75rem; background: var(--navy); color: #fff; border-radius: 12px; padding: 0.55rem 0.9rem; opacity: 0; transform: translateY(12px); transition: all 0.5s; }
.rule.on { opacity: 1; transform: none; }
.rule b { color: #ffd479; }
</style>
