<script setup lang="ts">
// One ACME order, message by message, then the renewal rhythm. The slide needs `clicks: 7`.
// Lanes: lego (VM) · HAProxy (VM) · step-ca. A packet travels along each new message.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
// lane x positions in %
const X = { lego: 12, hap: 45, ca: 85 }
const msgs = [
  { from: 'lego', to: 'ca', t: 'POST new-order: app.pki.lab', d: 'JWS signed with the ACME account key' },
  { from: 'ca', to: 'lego', t: 'challenge http-01 + token', d: 'prove you control the NAME' },
  { from: 'ca', to: 'hap', t: 'GET http://app.pki.lab/.well-known/acme-challenge/…', d: 'step-ca resolves the name itself (pki-dns)', via: true },
  { from: 'lego', to: 'ca', t: 'finalize: CSR', d: 'new key every time (EC P-256)' },
  { from: 'ca', to: 'lego', t: 'certificate: leaf + Edge CA G1', d: 'template: serverAuth only · 10 minutes' },
  { from: 'lego', to: 'hap', t: 'deploy hook: set ssl cert + commit', d: 'runtime API: no reload, no dropped connection' },
] as const
function pos(m: typeof msgs[number]) {
  const a = X[m.from], b = X[m.to]
  return { left: Math.min(a, b) + '%', width: Math.abs(b - a) + '%', dir: b > a ? 'r' : 'l' }
}
</script>

<template>
  <div class="af">
    <div class="lanes">
      <div class="lane" :style="{ left: X.lego + '%' }"><div class="ln-h">lego<br><small>VM · systemd timer</small></div></div>
      <div class="lane" :style="{ left: X.hap + '%' }"><div class="ln-h">HAProxy<br><small>:80 → lego :8888 · :443</small></div></div>
      <div class="lane ca" :style="{ left: X.ca + '%' }"><div class="ln-h">step-ca<br><small>Edge CA G1</small></div></div>
    </div>
    <div class="msgs">
      <div v-for="(m, i) in msgs" :key="i" class="msg" :class="{ on: s >= i + 1, cur: s === i + 1 }">
        <div class="track" :style="{ left: pos(m).left, width: pos(m).width }" :class="pos(m).dir">
          <div class="line" />
          <div class="pkt" />
          <div class="lbl">{{ m.t }}<span>{{ m.d }}</span></div>
        </div>
      </div>
    </div>
    <div class="life" :class="{ on: s >= 7 }">
      <div class="lh">The rhythm: a 10-minute cert, lego checks every 60 s and renews at about half</div>
      <div class="bar">
        <div v-for="k in 4" :key="k" class="seg" :style="{ animationDelay: `${(k - 1) * 1.1}s` }">
          <span class="fill" /><span class="mark">renew</span>
        </div>
      </div>
      <div class="lf mono">journalctl -t lego-deploy → a new serial about every 5 minutes · 182 requests during a renewal, 0 failed</div>
    </div>
  </div>
</template>

<style scoped>
.af { position: relative; margin-top: 0.2rem; }
.lanes { position: relative; height: 2.6rem; }
.lane { position: absolute; transform: translateX(-50%); top: 0; text-align: center; }
.lane::after { content: ''; position: absolute; left: 50%; top: 2.5rem; width: 2px; height: 15.5rem; background: repeating-linear-gradient(#cfd6e4 0 5px, transparent 5px 10px); }
.ln-h { font-weight: 800; font-size: 0.82rem; color: var(--navy); background: #fff; border: 1px solid var(--card-line); border-radius: 10px; padding: 0.2rem 0.7rem; line-height: 1.15; }
.ln-h small { font: 500 0.52rem 'JetBrains Mono', monospace; color: var(--faint); }
.lane.ca .ln-h { background: var(--edge-soft); border-color: var(--edge); color: var(--edge); }
.msgs { position: relative; height: 15.5rem; }
.msg { position: relative; height: 2.55rem; opacity: 0; transition: opacity 0.4s; }
.msg.on { opacity: 0.5; }
.msg.cur { opacity: 1; }
.track { position: absolute; top: 1.4rem; height: 2px; }
.line { position: absolute; inset: 0; background: var(--edge); transform: scaleX(0); transition: transform 0.7s ease; }
.track.r .line { transform-origin: left; } .track.l .line { transform-origin: right; }
.msg.on .line { transform: scaleX(1); }
.track::after { content: ''; position: absolute; top: -4px; border: 5px solid transparent; opacity: 0; transition: opacity 0.2s 0.6s; }
.track.r::after { right: -2px; border-left: 8px solid var(--edge); border-right: 0; }
.track.l::after { left: -2px; border-right: 8px solid var(--edge); border-left: 0; }
.msg.on .track::after { opacity: 1; }
.pkt { position: absolute; top: -5px; width: 12px; height: 12px; border-radius: 99px; background: var(--edge); box-shadow: 0 0 12px var(--edge); opacity: 0; }
.msg.cur .track.r .pkt { animation: goR 0.9s ease forwards; } .msg.cur .track.l .pkt { animation: goL 0.9s ease forwards; }
@keyframes goR { 0% { left: 0; opacity: 1; } 90% { opacity: 1; } 100% { left: calc(100% - 12px); opacity: 0; } }
@keyframes goL { 0% { left: calc(100% - 12px); opacity: 1; } 90% { opacity: 1; } 100% { left: 0; opacity: 0; } }
.lbl { position: absolute; bottom: 5px; left: 0; right: 0; text-align: center; font: 700 0.62rem 'JetBrains Mono', monospace; color: var(--navy); white-space: nowrap; }
.lbl span { display: block; font: 500 0.54rem 'IBM Plex Sans', sans-serif; color: var(--faint); position: absolute; top: 22px; left: 0; right: 0; }
.life { margin-top: 0.4rem; background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.5rem 0.8rem; opacity: 0; transform: translateY(10px); transition: all 0.5s; }
.life.on { opacity: 1; transform: none; }
.lh { font-size: 0.72rem; font-weight: 700; color: var(--navy); margin-bottom: 0.35rem; }
.bar { display: flex; gap: 4px; }
.seg { flex: 1; height: 14px; border-radius: 4px; background: var(--edge-soft); position: relative; overflow: visible; }
.fill { position: absolute; left: 0; top: 0; bottom: 0; border-radius: 4px; background: linear-gradient(90deg, var(--edge), #e0802f); width: 0; }
.life.on .fill { animation: fill 4.4s linear infinite; animation-delay: inherit; }
.seg { animation-delay: inherit; }
@keyframes fill { 0% { width: 0; } 50% { width: 50%; } 100% { width: 50%; } }
.mark { position: absolute; left: 50%; top: 100%; margin-top: 1px; font: 700 0.5rem 'JetBrains Mono', monospace; color: var(--edge); transform: translateX(-50%); }
.lf { font-size: 0.56rem; color: var(--faint); margin-top: 0.85rem; }
</style>
