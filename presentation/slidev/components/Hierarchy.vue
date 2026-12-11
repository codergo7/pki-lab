<script setup lang="ts">
// The CA hierarchy built in the ceremony. The slide needs `clicks: 6`.
//  1 offline root   2 four intermediates, one per purpose   3 name constraints   4 EKU + lifetime
//  5 the ceremony's throwaway leaves: what each CA may NOT sign   6 narrowest anchor: who trusts which CA
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const cas = [
  { k: 'edge', n: 'Edge CA G1', where: 'step-ca (ACME)', nc: 'DNS pki.lab · no IPs', eku: 'serverAuth', life: '1 y · leaves 10 min',
    test: 'www.example.com', who: 'laptops, browsers', anchorOk: false },
  { k: 'k8s', n: 'Kubernetes CA', where: 'kubeadm (extraMounts)', nc: 'cluster names · 10.96/12 · 172.30.0/24', eku: 'server + client', life: '2 y',
    test: 'api.evil.example', who: 'apiserver --client-ca-file', anchorOk: true },
  { k: 'mesh', n: 'Mesh CA G1', where: 'istiod → istio-csr', nc: 'URI pki.lab · DNS istio-system.svc', eku: 'server + client', life: '1 y · leaves 1 h',
    test: 'spiffe://evil.lab/…', who: 'sidecars (after phase 7)', anchorOk: true },
  { k: 'int', n: 'Internal CA G1', where: 'cert-manager', nc: 'DNS pki.lab · cluster.local', eku: 'per Certificate', life: '1 y · leaves 24 h',
    test: 'www.google.com', who: 'gateway client CA (-cacert)', anchorOk: true },
]
</script>

<template>
  <div class="hy">
    <div class="root" :class="{ on: s >= 1 }">
      <div class="vault">🔒</div>
      <div>
        <div class="rn">Root CA R1</div>
        <div class="rd">P-384 · 10 years · pathlen:1 · key encrypted, offline · signs only intermediates</div>
      </div>
    </div>
    <svg class="lines" viewBox="0 0 1000 60" preserveAspectRatio="none">
      <path v-for="(x, i) in [125, 375, 625, 875]" :key="i" :d="`M500,0 C500,30 ${x},30 ${x},60`" class="ln" :class="{ on: s >= 2 }"
            :style="{ transitionDelay: `${i * 0.12}s` }" />
    </svg>
    <div class="ints">
      <div v-for="(c, i) in cas" :key="c.k" class="ca" :class="[c.k, { on: s >= 2 }]" :style="{ transitionDelay: `${0.25 + i * 0.12}s` }">
        <div class="cn">{{ c.n }}</div>
        <div class="cw">{{ c.where }}</div>
        <div class="row" :class="{ on: s >= 3 }"><span>NC</span>{{ c.nc }}</div>
        <div class="row" :class="{ on: s >= 4 }"><span>EKU</span>{{ c.eku }}</div>
        <div class="row" :class="{ on: s >= 4 }"><span>life</span>{{ c.life }}</div>
        <div class="test" :class="{ on: s >= 5 }" :style="{ transitionDelay: `${i * 0.2}s` }">
          signs <span class="mono">{{ c.test }}</span> <span class="stamp bad">REFUSED</span>
        </div>
        <div class="trust" :class="{ on: s >= 6 }" :style="{ transitionDelay: `${i * 0.15}s` }">
          trusted by: <b>{{ c.who }}</b>
        </div>
      </div>
    </div>
    <div class="rule" :class="{ on: s >= 6 }">
      Narrowest anchor: each verifier trusts the <b>one</b> intermediate it needs, not the root.
      Otherwise every CA under the root can speak for every system.
    </div>
  </div>
</template>

<style scoped>
.hy { margin-top: 0.2rem; }
.root { display: flex; gap: 0.8rem; align-items: center; margin: 0 auto; width: 31rem; padding: 0.6rem 1rem; border-radius: 14px;
  background: linear-gradient(135deg, #fff8e6, var(--root-soft)); border: 2px solid var(--root); box-shadow: 0 14px 30px -18px rgba(168,120,10,.8);
  opacity: 0; transform: translateY(-20px) scale(0.95); transition: all 0.7s cubic-bezier(0.2, 0.8, 0.2, 1.2); }
.root.on { opacity: 1; transform: none; }
.vault { font-size: 1.6rem; animation: float 3s ease-in-out infinite; }
@keyframes float { 50% { transform: translateY(-3px); } }
.rn { font-weight: 800; color: var(--root); font-size: 1rem; }
.rd { font: 0.6rem 'JetBrains Mono', monospace; color: var(--muted); }
.lines { width: 100%; height: 2.3rem; display: block; }
.ln { fill: none; stroke: var(--root); stroke-width: 2; stroke-dasharray: 200; stroke-dashoffset: 200; transition: stroke-dashoffset 0.8s ease; vector-effect: non-scaling-stroke; }
.ln.on { stroke-dashoffset: 0; }
.ints { display: grid; grid-template-columns: repeat(4, 1fr); gap: 0.7rem; }
.ca { background: #fff; border-radius: 12px; padding: 0.55rem 0.65rem; border-top: 5px solid; box-shadow: 0 10px 24px -16px rgba(20,33,61,.4);
  opacity: 0; transform: translateY(24px); transition: all 0.6s cubic-bezier(0.2, 0.8, 0.2, 1.1); min-height: 11.5rem; }
.ca.on { opacity: 1; transform: none; }
.ca.edge { border-color: var(--edge); } .ca.k8s { border-color: var(--k8s); } .ca.mesh { border-color: var(--mesh); } .ca.int { border-color: var(--int); }
.cn { font-weight: 800; font-size: 0.86rem; }
.edge .cn { color: var(--edge); } .k8s .cn { color: var(--k8s); } .mesh .cn { color: var(--mesh); } .int .cn { color: var(--int); }
.cw { font: 0.58rem 'JetBrains Mono', monospace; color: var(--faint); margin-bottom: 0.3rem; }
.row { font: 0.6rem/1.4 'JetBrains Mono', monospace; color: var(--ink); opacity: 0; transform: translateX(-8px); transition: all 0.4s; }
.row.on { opacity: 1; transform: none; }
.row span { display: inline-block; width: 2.4rem; color: var(--faint); }
.test { margin-top: 0.35rem; font-size: 0.6rem; color: var(--muted); opacity: 0; transform: scale(0.8); transition: all 0.45s cubic-bezier(0.2, 0.8, 0.2, 1.5); }
.test.on { opacity: 1; transform: none; }
.trust { margin-top: 0.35rem; font-size: 0.6rem; padding: 0.25rem 0.4rem; border-radius: 6px; background: var(--paper); color: var(--muted);
  opacity: 0; transition: all 0.45s; }
.trust.on { opacity: 1; }
.rule { margin-top: 0.7rem; text-align: center; font-size: 0.8rem; color: var(--navy); background: #fff; border: 1px dashed var(--root); border-radius: 10px; padding: 0.4rem;
  opacity: 0; transform: translateY(8px); transition: all 0.5s 0.4s; }
.rule.on { opacity: 1; transform: none; }
</style>
