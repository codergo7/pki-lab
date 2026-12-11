<script setup lang="ts">
// The whole lab as one map of trust relationships. One click per hop, coloured by the CA that
// secures it; packets move along every visible hop. The slide needs `clicks: 7`.
//  1 laptop -> LB (Edge CA, ACME)   2 LB -> gateway (Internal, mTLS)   3 mesh (Mesh CA, STRICT)
//  4 passthrough pt.pki.lab         5 out-of-mesh pod                  6 mesh -> external (egress)
//  7 the Kubernetes CA, and the offline root above everything
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const c = computed(() => $clicks.value)

const hops = [
  { at: 1, d: 'M132,196 L198,178', col: 'var(--edge)', lbl: 'TLS · Edge CA', lx: 120, ly: 160 },
  { at: 1, d: 'M262,148 L262,82', col: 'var(--edge)', lbl: 'ACME http-01', lx: 270, ly: 118, dash: true },
  { at: 2, d: 'M352,176 L448,176', col: 'var(--int)', lbl: 'mTLS · Internal', lx: 356, ly: 166 },
  { at: 3, d: 'M582,168 C610,140 620,110 648,104', col: 'var(--mesh)', lbl: 'mesh mTLS', lx: 560, ly: 122 },
  { at: 3, d: 'M788,104 L762,104', col: 'var(--mesh)', lbl: 'SPIFFE', lx: 755, ly: 92 },
  { at: 4, d: 'M132,212 C170,236 300,232 352,214 L448,200 C560,210 600,214 648,214', col: 'var(--int)', lbl: 'pt.pki.lab: passthrough, TLS ends in the pod', lx: 150, ly: 250, dash: true },
  { at: 5, d: 'M690,288 C640,260 600,240 560,206', col: 'var(--int)', lbl: 'own cert → gateway', lx: 520, ly: 290 },
  { at: 6, d: 'M850,126 C930,370 470,390 352,312', col: 'var(--int)', lbl: 'sidecar originates mTLS → ext.pki.lab', lx: 520, ly: 382 },
]
const vis = computed(() => hops.filter(h => c.value >= h.at))
</script>

<template>
  <svg viewBox="0 0 940 400" class="tm">
    <defs>
      <filter id="sh" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="3" stdDeviation="4" flood-opacity="0.12" /></filter>
    </defs>

    <!-- offline root -->
    <g class="node" :class="{ on: c >= 7 }">
      <rect x="20" y="16" width="150" height="54" rx="10" fill="var(--root-soft)" stroke="var(--root)" stroke-width="1.5" filter="url(#sh)" />
      <text x="95" y="38" class="nt" fill="var(--root)">Root CA R1</text>
      <text x="95" y="56" class="ns">offline · signs 4 CAs</text>
    </g>

    <!-- laptop -->
    <g class="node on" style="transition-delay: .05s">
      <rect x="20" y="170" width="112" height="60" rx="10" fill="#fff" stroke="#cfd6e4" filter="url(#sh)" />
      <text x="76" y="196" class="nt">laptop</text>
      <text x="76" y="214" class="ns">curl --cacert root</text>
    </g>

    <!-- VM -->
    <rect x="180" y="124" width="190" height="220" rx="14" class="zone" />
    <text x="190" y="140" class="zl">VM pki-lb (multipass)</text>
    <g class="node on" style="transition-delay: .1s">
      <rect x="198" y="150" width="154" height="54" rx="10" fill="#fff" stroke="#cfd6e4" filter="url(#sh)" />
      <text x="275" y="174" class="nt">HAProxy</text>
      <text x="275" y="192" class="ns">app · pt · lego</text>
    </g>
    <g class="node on" style="transition-delay: .15s">
      <rect x="198" y="286" width="154" height="44" rx="10" fill="#fff" stroke="#cfd6e4" filter="url(#sh)" />
      <text x="275" y="306" class="nt">ext.pki.lab</text>
      <text x="275" y="321" class="ns">:8443 · client cert required</text>
    </g>

    <!-- step-ca -->
    <g class="node on" style="transition-delay: .2s">
      <rect x="198" y="30" width="154" height="52" rx="10" fill="var(--edge-soft)" stroke="var(--edge)" filter="url(#sh)" />
      <text x="275" y="52" class="nt" fill="var(--edge)">step-ca</text>
      <text x="275" y="70" class="ns">Edge CA · 10-min certs</text>
    </g>

    <!-- cluster -->
    <rect x="420" y="20" width="505" height="345" rx="16" class="zone k8s" />
    <text x="432" y="38" class="zl">kind cluster pki-lab</text>
    <rect x="630" y="56" width="285" height="190" rx="12" class="zone ns" />
    <text x="640" y="72" class="zl">namespace app · STRICT</text>

    <g class="node on" style="transition-delay: .25s">
      <rect x="448" y="148" width="134" height="58" rx="10" fill="#fff" stroke="#cfd6e4" filter="url(#sh)" />
      <text x="515" y="172" class="nt">ingress gateway</text>
      <text x="515" y="190" class="ns">gw.pki.lab · MUTUAL</text>
    </g>
    <g class="node on" style="transition-delay: .3s">
      <rect x="648" y="84" width="114" height="42" rx="10" fill="#fff" stroke="#cfd6e4" filter="url(#sh)" />
      <text x="705" y="110" class="nt">web</text>
    </g>
    <g class="node on" style="transition-delay: .35s">
      <rect x="788" y="84" width="114" height="42" rx="10" fill="#fff" stroke="#cfd6e4" filter="url(#sh)" />
      <text x="845" y="110" class="nt">client</text>
    </g>
    <g class="node on" style="transition-delay: .4s">
      <rect x="648" y="192" width="114" height="42" rx="10" fill="#fff" stroke="#cfd6e4" filter="url(#sh)" />
      <text x="705" y="212" class="nt">secure</text>
      <text x="705" y="226" class="ns">own TLS</text>
    </g>
    <g class="node on" style="transition-delay: .45s">
      <rect x="640" y="282" width="130" height="50" rx="10" fill="#fff" stroke="#cfd6e4" stroke-dasharray="4 3" filter="url(#sh)" />
      <text x="705" y="304" class="nt">legacy/curl</text>
      <text x="705" y="320" class="ns">no sidecar</text>
    </g>
    <g class="node" :class="{ on: c >= 7 }">
      <rect x="790" y="282" width="120" height="50" rx="10" fill="var(--k8s-soft)" stroke="var(--k8s)" filter="url(#sh)" />
      <text x="850" y="304" class="nt" fill="var(--k8s)">apiserver</text>
      <text x="850" y="320" class="ns">Kubernetes CA</text>
    </g>

    <!-- hops -->
    <g v-for="(h, i) in vis" :key="i" class="hop">
      <path :d="h.d" fill="none" :stroke="h.col" stroke-width="3" stroke-linecap="round" :class="h.dash ? 'flow slow' : ''" opacity="0.9" />
      <circle r="4.5" :fill="h.col"><animateMotion :path="h.d" dur="2.2s" repeatCount="indefinite" /></circle>
      <text :x="h.lx" :y="h.ly" class="hl" :fill="h.col">{{ h.lbl }}</text>
    </g>

    <!-- out-of-mesh direct: refused -->
    <g v-if="c >= 5" class="hop">
      <path d="M705,282 L705,236" stroke="var(--red)" stroke-width="2.5" stroke-dasharray="4 4" />
      <text x="712" y="262" class="hl" fill="var(--red)">✘ reset</text>
    </g>

    <!-- root signs everything -->
    <g v-if="c >= 7" class="hop">
      <path d="M170,44 C190,44 190,52 198,54" stroke="var(--root)" stroke-width="2" class="flow" fill="none" />
      <path d="M170,40 C420,0 760,0 850,282" stroke="var(--root)" stroke-width="1.6" class="flow slow" fill="none" opacity="0.6" />
      <text x="540" y="14" class="hl" fill="var(--root)">every chain ends at R1 · each hop trusts a different part of it</text>
    </g>
  </svg>
</template>

<style scoped>
.tm { width: 100%; height: auto; margin-top: 0.2rem; }
.zone { fill: rgba(36, 89, 201, 0.035); stroke: #d6dcea; stroke-dasharray: 5 4; }
.zone.k8s { fill: rgba(36, 89, 201, 0.04); }
.zone.ns { fill: rgba(109, 63, 209, 0.04); stroke: #d9cff3; }
.zl { font: 600 9.5px 'JetBrains Mono', monospace; fill: #7a8496; letter-spacing: 0.04em; }
.nt { font: 700 12.5px 'IBM Plex Sans', sans-serif; fill: var(--navy); text-anchor: middle; }
.ns { font: 500 9px 'JetBrains Mono', monospace; fill: #7a8496; text-anchor: middle; }
.hl { font: 700 9.5px 'JetBrains Mono', monospace; }
.node { opacity: 0; transform: translateY(10px); transition: all 0.6s cubic-bezier(0.2, 0.8, 0.2, 1); transform-box: fill-box; }
.node.on { opacity: 1; transform: none; }
.hop { animation: hopin 0.7s ease both; }
.hop path { stroke-dashoffset: 0; }
@keyframes hopin { from { opacity: 0; } to { opacity: 1; } }
</style>
