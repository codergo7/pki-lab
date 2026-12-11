<script setup lang="ts">
// Crossing boundaries: who terminates TLS on each path. The slide needs `clicks: 5`.
//  1 re-encrypt: 3 TLS sessions, 3 CAs   2 XFCC records the hops
//  3 passthrough: one TLS session, the LB only reads SNI   4 out-of-mesh pod via the gateway
//  5 egress: a mesh pod calls a service outside, with its own client cert
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
</script>

<template>
  <div class="bf">
    <svg viewBox="0 0 900 340" class="svg">
      <defs>
        <marker id="bfa" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
          <path d="M0,0 L10,5 L0,10 z" fill="#5b6b86" />
        </marker>
      </defs>
      <!-- zones -->
      <rect x="180" y="20" width="160" height="310" rx="16" class="zone vm" />
      <text x="260" y="40" class="zt">VM · HAProxy</text>
      <rect x="380" y="20" width="505" height="310" rx="16" class="zone k8s" />
      <text x="632" y="40" class="zt">kind · Istio mesh</text>

      <!-- nodes -->
      <g class="node"><rect x="20" y="80" width="120" height="50" rx="10" /><text x="80" y="102">laptop</text><text x="80" y="119" class="sm">curl</text></g>
      <g class="node"><rect x="200" y="80" width="120" height="50" rx="10" /><text x="260" y="102">:443</text><text x="260" y="119" class="sm">SNI router</text></g>
      <g class="node gw"><rect x="420" y="80" width="130" height="50" rx="10" /><text x="485" y="102">gateway</text><text x="485" y="119" class="sm">MUTUAL</text></g>
      <g class="node"><rect x="720" y="80" width="140" height="50" rx="10" /><text x="790" y="102">app/web</text><text x="790" y="119" class="sm">sidecar</text></g>
      <g class="node" :class="{ ghost: s < 3 }"><rect x="720" y="160" width="140" height="50" rx="10" /><text x="790" y="182">app/secure</text><text x="790" y="199" class="sm">own TLS :8443</text></g>
      <g class="node" :class="{ ghost: s < 4 }"><rect x="420" y="250" width="130" height="50" rx="10" class="out" /><text x="485" y="272">legacy/curl</text><text x="485" y="289" class="sm">no sidecar</text></g>
      <g class="node" :class="{ ghost: s < 5 }"><rect x="720" y="250" width="140" height="50" rx="10" /><text x="790" y="272">app/client</text><text x="790" y="289" class="sm">sidecar</text></g>
      <g class="node" :class="{ ghost: s < 5 }"><rect x="200" y="250" width="120" height="50" rx="10" /><text x="260" y="272">:8443</text><text x="260" y="289" class="sm">ext.pki.lab</text></g>

      <!-- 1: re-encrypt -->
      <g class="seg" :class="{ on: s >= 1, dim: s >= 3 }">
        <path d="M140,98 L200,98" class="l edge flow" marker-end="url(#bfa)" />
        <text x="170" y="88" class="lab edge">Edge</text>
        <path d="M320,98 L420,98" class="l int flow" marker-end="url(#bfa)" />
        <text x="370" y="88" class="lab int">mTLS · Internal</text>
        <path d="M550,98 L720,98" class="l mesh flow" marker-end="url(#bfa)" />
        <text x="635" y="88" class="lab mesh">mesh mTLS · Mesh G1</text>
      </g>
      <!-- 2: xfcc -->
      <g class="seg" :class="{ on: s >= 2, dim: s >= 3 }">
        <rect x="560" y="122" width="150" height="34" rx="6" class="xf" />
        <text x="635" y="136" class="xft">XFCC 1: DNS=lb.pki.lab</text>
        <text x="635" y="150" class="xft">XFCC 2: …/sa/istio-gateway</text>
      </g>
      <!-- 3: passthrough -->
      <g class="seg" :class="{ on: s >= 3, dim: s >= 4 }">
        <path d="M80,130 L80,190 L720,190" class="l int flow thick" marker-end="url(#bfa)" />
        <text x="300" y="180" class="lab int">pt.pki.lab · ONE TLS session · Internal cert of app/secure</text>
        <text x="300" y="208" class="lab muted">LB and gateway read only the SNI, never the bytes</text>
      </g>
      <!-- 4: legacy -->
      <g class="seg" :class="{ on: s >= 4, dim: s >= 5 }">
        <path d="M485,250 L485,130" class="l int flow" marker-end="url(#bfa)" />
        <text x="492" y="228" class="lab int" text-anchor="start">mTLS · Internal cert</text>
        <text x="492" y="242" class="lab muted" text-anchor="start">CN curl.legacy…</text>
      </g>
      <!-- 5: egress -->
      <g class="seg" :class="{ on: s >= 5 }">
        <path d="M720,275 L320,275" class="l int flow" marker-end="url(#bfa)" />
        <text x="500" y="320" class="lab int">sidecar adds client cert (DestinationRule MUTUAL)</text>
        <text x="790" y="318" class="lab muted">app sends plain HTTP :80</text>
      </g>
    </svg>
    <div class="cap">
      <transition name="pop" mode="out-in">
        <div v-if="s <= 0" key="0" class="c">Three ways in, one way out. Each arrow is a TLS session. Count them.</div>
        <div v-else-if="s === 1" key="1" class="c"><b>Re-encrypt:</b> three sessions, three CAs. Each hop proves itself to the next one.</div>
        <div v-else-if="s === 2" key="2" class="c"><b>XFCC:</b> one entry per hop. The app sees who called the gateway and who the gateway is.</div>
        <div v-else-if="s === 3" key="3" class="c"><b>Passthrough:</b> end-to-end secret, but no WAF, no headers, no XFCC. The pod owns its key.</div>
        <div v-else-if="s === 4" key="4" class="c"><b>Out of mesh:</b> give the pod a real cert and send it through the gateway. Not PERMISSIVE.</div>
        <div v-else key="5" class="c"><b>Egress:</b> the app stays simple; the sidecar adds the client cert. The price: RBAC <span class="mono">list secrets</span>.</div>
      </transition>
    </div>
  </div>
</template>

<style scoped>
.bf { margin-top: 0.2rem; }
.svg { width: 100%; height: 330px; }
.zone { fill: none; stroke-width: 2; stroke-dasharray: 5 6; }
.zone.vm { stroke: var(--edge); fill: rgba(194, 87, 12, 0.04); }
.zone.k8s { stroke: var(--k8s); fill: rgba(36, 89, 201, 0.04); }
.zt { font: 700 12px 'JetBrains Mono', monospace; fill: #5b6b86; text-anchor: middle; }
.node rect { fill: #fff; stroke: var(--navy); stroke-width: 1.6; }
.node rect.out { stroke-dasharray: 4 4; }
.node.gw rect { stroke: var(--int); stroke-width: 2.4; }
.node text { font: 700 13px Inter, sans-serif; fill: var(--navy); text-anchor: middle; }
.node text.sm { font: 500 10px 'JetBrains Mono', monospace; fill: #5b6b86; }
.node { transition: opacity 0.5s; } .node.ghost { opacity: 0.15; }
.seg { opacity: 0; transition: opacity 0.6s; } .seg.on { opacity: 1; } .seg.on.dim { opacity: 0.22; }
.l { fill: none; stroke-width: 3; } .l.thick { stroke-width: 4.5; }
.l.edge { stroke: var(--edge); } .l.int { stroke: var(--int); } .l.mesh { stroke: var(--mesh); }
.lab { font: 700 10.5px 'JetBrains Mono', monospace; text-anchor: middle; }
.lab.edge { fill: var(--edge); } .lab.int { fill: var(--int); } .lab.mesh { fill: var(--mesh); } .lab.muted { fill: #8592a8; font-weight: 500; }
.xf { fill: var(--navy); }
.xft { font: 600 9.5px 'JetBrains Mono', monospace; fill: #ffd479; text-anchor: middle; }
.cap { min-height: 2.2rem; display: flex; justify-content: center; }
.c { background: #fff; border: 1px solid var(--card-line); border-radius: 99px; padding: 0.35rem 1.1rem; font-size: 0.78rem; color: var(--ink); box-shadow: 0 10px 24px -18px rgba(20,33,61,.6); }
.c b { color: var(--navy); }
</style>
