<script setup lang="ts">
// Rotating the mesh intermediate G1 → G2 with traffic running. The slide needs `clicks: 5`.
//  1 ceremony: Root R1 signs Mesh G2   2 OVERLAP: the mesh anchor becomes G1 + G2 (it is narrow: G1 only before)
//  3 SWITCH: the issuer Secret now holds G2; istio-csr + istiod restart   4 workloads move one by one
//  5 RETIRE: anchor = G2 only; a G1 cert is refused. Counter: 0 failed requests in 6 rounds.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const pods = ['gateway', 'web', 'client', 'secure']
const podCa = (_i: number) => (s.value >= 4 ? 'g2' : 'g1') // staggered by transitionDelay
const phase = computed(() => (s.value >= 5 ? 'RETIRE' : s.value >= 3 ? 'SWITCH' : s.value >= 2 ? 'OVERLAP' : s.value >= 1 ? 'PREPARE' : ''))
</script>

<template>
  <div class="rd">
    <div class="tree">
      <div class="root"><span class="ic">🏛</span> Root R1 <small>offline · signs G1 and G2</small></div>
      <div class="kids">
        <div class="ca g1" :class="{ gone: s >= 5, act: s < 3 }">
          Mesh G1 <span v-if="s < 3" class="tag">issuing</span><span v-else-if="s < 5" class="tag soft">still trusted</span><span v-else class="tag x">retired</span>
        </div>
        <div class="ca g2" :class="{ on: s >= 1, act: s >= 3 }">
          Mesh G2 <span v-if="s >= 3" class="tag">issuing</span><span v-else-if="s >= 1" class="tag soft">ready</span>
        </div>
      </div>
    </div>
    <div class="steps">
      <div v-for="(p, i) in ['PREPARE', 'OVERLAP', 'SWITCH', 'RETIRE']" :key="p" class="st" :class="{ on: s >= i + 1, cur: phase === p }">
        <div class="n">{{ i + 1 }}</div>
        <div class="t">{{ p }}</div>
        <div class="d">{{ ['ceremony: R1 signs G2', 'anchor = G1 + G2: every peer trusts G2 before it is used', 'issuer Secret mesh-ca ← G2; restart istio-csr + istiod; pods roll', 'anchor = G2 only · a G1 cert → unknown ca'][i] }}</div>
      </div>
    </div>
    <div class="pods">
      <div v-for="(p, i) in pods" :key="p" class="pod" :class="podCa(i)" :style="{ transitionDelay: s >= 4 ? `${i * 0.35}s` : '0s' }">
        <div class="pn">{{ p }}</div>
        <div class="pc">{{ podCa(i) === 'g2' ? 'G2' : 'G1' }}</div>
      </div>
      <div class="ctr" :class="{ on: s >= 3 }">
        <div class="cn">0</div>
        <div class="cl">failed requests<br><small>6 rounds · 114–132 req each</small></div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.rd { display: grid; grid-template-columns: 15rem 1fr; grid-template-rows: auto auto; gap: 0.8rem 1.2rem; margin-top: 0.4rem; }
.tree { text-align: center; }
.root { background: var(--root-soft); color: var(--root); border: 2px solid var(--root); border-radius: 12px; padding: 0.45rem; font-weight: 800; }
.root small { display: block; font: 600 0.52rem 'JetBrains Mono', monospace; color: var(--muted); }
.ic { font-size: 1rem; }
.kids { display: grid; grid-template-columns: 1fr 1fr; gap: 0.5rem; margin-top: 0.9rem; position: relative; }
.kids::before { content: ''; position: absolute; top: -0.9rem; left: 25%; right: 25%; height: 0.9rem; border: 2px solid var(--line); border-bottom: 0; border-radius: 8px 8px 0 0; }
.ca { border-radius: 10px; padding: 0.4rem 0.3rem; font-weight: 800; font-size: 0.78rem; background: #fff; border: 2px solid var(--mesh); color: var(--mesh); transition: all 0.6s; }
.ca.g2 { opacity: 0; transform: translateY(-20px) scale(0.6); }
.ca.g2.on { opacity: 1; transform: none; }
.ca.act { background: var(--mesh); color: #fff; box-shadow: 0 0 0 6px rgba(109,63,209,0.15); }
.ca.gone { opacity: 0.35; filter: grayscale(1); text-decoration: line-through; }
.tag { display: block; font: 600 0.5rem 'JetBrains Mono', monospace; opacity: 0.85; }
.tag.x { color: var(--red); }
.steps { display: flex; flex-direction: column; gap: 0.35rem; }
.st { display: grid; grid-template-columns: 1.6rem 6rem 1fr; align-items: center; gap: 0.5rem; background: #fff; border: 1px solid var(--card-line); border-radius: 10px; padding: 0.3rem 0.6rem;
  opacity: 0.25; transition: all 0.45s; }
.st.on { opacity: 1; }
.st.cur { border-color: var(--mesh); box-shadow: 0 0 0 2px var(--mesh); transform: translateX(6px); }
.n { width: 1.4rem; height: 1.4rem; border-radius: 99px; background: var(--navy); color: #fff; display: grid; place-items: center; font-weight: 800; font-size: 0.7rem; }
.t { font: 800 0.72rem 'JetBrains Mono', monospace; color: var(--navy); }
.d { font-size: 0.66rem; color: var(--muted); }
.pods { grid-column: 1 / -1; display: flex; gap: 0.6rem; align-items: stretch; }
.pod { flex: 1; border-radius: 12px; padding: 0.4rem; text-align: center; background: #fff; border: 2px solid var(--mesh); transition: all 0.6s cubic-bezier(0.2, 0.8, 0.2, 1.3); }
.pod.g2 { background: var(--mesh); transform: translateY(-4px); }
.pod.g2 .pn, .pod.g2 .pc { color: #fff; }
.pn { font-weight: 700; font-size: 0.72rem; color: var(--navy); }
.pc { font: 800 0.95rem 'JetBrains Mono', monospace; color: var(--mesh); }
.ctr { flex: 1.4; display: flex; align-items: center; gap: 0.6rem; justify-content: center; border-radius: 12px; background: var(--green-soft); opacity: 0; transform: scale(0.8); transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1.4); }
.ctr.on { opacity: 1; transform: none; }
.cn { font-size: 2.2rem; font-weight: 800; color: var(--green); line-height: 1; }
.cl { font-size: 0.64rem; font-weight: 700; color: var(--green); line-height: 1.2; }
.cl small { font-weight: 500; color: var(--muted); }
</style>
