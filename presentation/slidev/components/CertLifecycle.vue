<script setup lang="ts">
// Beginner: the life of a certificate, and three possible endings. The slide needs `clicks: 6`.
//  1 issued: valid from notBefore to notAfter   2 in use: time passes
//  3 RENEW at about 2/3 of the life: new cert (and new key) overlaps the old one; the server switches
//  4 scenario: nobody renews → expired → outage   5 scenario: key stolen → revoke, re-issue now
//  6 short lives + automation: renewal is routine, a stolen key is useful only for a short time
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const now = computed(() => (s.value >= 3 ? 52 : s.value >= 2 ? 30 : s.value >= 1 ? 3 : 0))
const ends = [
  { at: 3, ic: '🔁', t: 'Renewed in time', d: 'new key, new cert, overlap; the server switches; nobody notices', k: 'ok' },
  { at: 4, ic: '⌛', t: 'Nobody renewed', d: 'notAfter passes → every handshake fails → the outage from slide 2', k: 'bad' },
  { at: 5, ic: '🔓', t: 'Key stolen', d: 'revoke the cert (CRL / OCSP), make a new key and cert now. Only clients that check revocation notice', k: 'warn' },
]
</script>

<template>
  <div class="lc">
    <div class="axis">
      <div />
      <div class="ax"><span style="left: 0">▾ issue (notBefore)</span><span class="mid" style="left: 42%">▾ ≈ ⅔: renew here</span><span style="left: 64%">▾ notAfter of v1</span></div>
    </div>

    <div class="tracks">
      <!-- happy path -->
      <div class="track">
        <div class="tl">🔁 renew</div>
        <div class="lane two">
          <div class="bar v1" :class="{ on: s >= 1, old: s >= 3 }" style="left: 0; width: 64%"><span>cert v1 · key A</span></div>
          <div class="bar v2 low" :class="{ on: s >= 3 }" style="left: 42%; width: 58%"><span>cert v2 · key B</span></div>
          <div class="ovz" :class="{ on: s >= 3 }" style="left: 42%; width: 22%" />
          <div class="ov" :class="{ on: s >= 3 }" style="left: 65%">◂ overlap: both valid, the server switches</div>
        </div>
      </div>
      <!-- forgot -->
      <div class="track" :class="{ dim: s < 4 }">
        <div class="tl">⌛ forgot</div>
        <div class="lane">
          <div class="bar v1" :class="{ on: s >= 4 }" style="left: 0; width: 64%"><span>cert v1 · key A</span></div>
          <div class="boom" :class="{ on: s >= 4 }" style="left: 64%">💥 expired · <span class="mono">certificate has expired (10)</span></div>
        </div>
      </div>
      <!-- stolen -->
      <div class="track" :class="{ dim: s < 5 }">
        <div class="tl">🔓 stolen</div>
        <div class="lane">
          <div class="bar v1 cut" :class="{ on: s >= 5 }" style="left: 0; width: 30%"><span>cert v1</span></div>
          <div class="zap" :class="{ on: s >= 5 }" style="left: 30%">⚡ revoke</div>
          <div class="bar v2" :class="{ on: s >= 5 }" style="left: 37%; width: 63%"><span>new key C · cert v2</span></div>
        </div>
      </div>
      <!-- short-lived -->
      <div class="track" :class="{ dim: s < 6 }">
        <div class="tl">⏱ short</div>
        <div class="lane">
          <div v-for="i in 12" :key="i" class="bar tiny" :class="{ on: s >= 6 }"
            :style="{ left: `${(i - 1) * 7.8}%`, width: '10.2%', transitionDelay: `${i * 0.07}s` }" />
        </div>
      </div>
      <div class="now" :style="{ left: `calc(5.6rem + (100% - 5.6rem) * ${now / 100})`, opacity: s >= 1 && s < 4 ? 1 : 0 }"><span>now</span></div>
    </div>

    <div class="ends">
      <div v-for="e in ends" :key="e.t" class="end" :class="[e.k, { on: s >= e.at }]">
        <div class="eh">{{ e.ic }} {{ e.t }}</div>
        <div class="ed">{{ e.d }}</div>
      </div>
      <div class="end short" :class="{ on: s >= 6 }">
        <div class="eh">⏱ Short-lived + automated</div>
        <div class="ed">our edge: 10 min · mesh (istio-csr): 1 h. Renewal runs many times a day, so it is always tested</div>
      </div>
    </div>
    <div class="words" :class="{ on: s >= 6 }">
      <span><b>renew</b> = new cert</span><span><b>rotate the key</b> = new key pair too</span><span><b>rotate the CA</b> = new intermediate (later today)</span>
    </div>
  </div>
</template>

<style scoped>
.lc { display: flex; flex-direction: column; gap: 0.6rem; margin-top: 0.3rem; }
.axis { display: grid; grid-template-columns: 5rem 1fr; gap: 0.6rem; }
.ax { position: relative; height: 0.9rem; }
.ax span { position: absolute; white-space: nowrap; font: 600 0.56rem 'JetBrains Mono', monospace; color: var(--faint); text-transform: uppercase; letter-spacing: 0.06em; transform: translateX(-0.3rem); }
.ax .mid { color: var(--blue); }
.tracks { position: relative; display: flex; flex-direction: column; gap: 0.5rem; }
.track { display: grid; grid-template-columns: 5rem 1fr; gap: 0.6rem; align-items: center; transition: opacity 0.4s; }
.track.dim { opacity: 0.18; }
.tl { font-weight: 700; font-size: 0.72rem; color: var(--navy); }
.lane.two { height: 3.2rem; }
.lane { position: relative; height: 1.9rem; background: #fff; border: 1px solid var(--card-line); border-radius: 8px; }
.bar { position: absolute; top: 0.25rem; height: 1.4rem; border-radius: 6px; display: flex; align-items: center; padding-left: 0.4rem; font: 700 0.6rem 'JetBrains Mono', monospace; color: #fff; white-space: nowrap; overflow: hidden;
  transform: scaleX(0); transform-origin: left; transition: transform 0.8s cubic-bezier(0.2, 0.8, 0.2, 1), opacity 0.5s; }
.bar.on { transform: scaleX(1); }
.bar.v1 { background: var(--blue); }
.bar.v1.old { opacity: 0.45; }
.bar.v2 { background: var(--green); }
.bar.low { top: 1.7rem; }
.bar.cut { background: var(--orange); }
.bar.tiny { background: var(--green); border: 1px solid #fff; }
.ov { position: absolute; top: 0.4rem; font: 700 0.58rem 'JetBrains Mono', monospace; color: var(--blue); white-space: nowrap; opacity: 0; transition: opacity 0.4s 0.8s; }
.ovz { position: absolute; top: 0.1rem; bottom: 0.1rem; border: 2px dashed var(--blue); border-radius: 8px; background: rgba(36, 89, 201, 0.08); opacity: 0; transition: opacity 0.4s 0.8s; }
.ovz.on { opacity: 1; }
.ov.on { opacity: 1; }
.boom, .zap { position: absolute; top: 0.2rem; font-size: 0.66rem; font-weight: 700; padding: 0.1rem 0.4rem; border-radius: 6px; white-space: nowrap; opacity: 0; transform: scale(0.6); transition: all 0.4s 0.7s cubic-bezier(0.3, 1.6, 0.5, 1); }
.boom { color: #fff; background: var(--red); margin-left: 0.3rem; }
.boom .mono { font-size: 0.56rem; }
.zap { color: #fff; background: var(--orange); margin-left: -0.4rem; z-index: 2; }
.boom.on, .zap.on { opacity: 1; transform: none; }
.now { position: absolute; top: -0.4rem; bottom: -0.2rem; width: 0; border-left: 2px dashed var(--navy); transition: left 1.2s cubic-bezier(0.4, 0, 0.2, 1), opacity 0.4s; pointer-events: none; }
.now span { position: absolute; bottom: -0.9rem; left: -0.9rem; font: 700 0.56rem 'JetBrains Mono', monospace; background: var(--navy); color: #fff; border-radius: 4px; padding: 0 0.25rem; }
.ends { display: grid; grid-template-columns: repeat(4, 1fr); gap: 0.5rem; margin-top: 0.3rem; }
.end { background: #fff; border: 1px solid var(--card-line); border-top: 4px solid var(--c, var(--faint)); border-radius: 10px; padding: 0.4rem 0.55rem; opacity: 0; transform: translateY(10px); transition: all 0.45s 0.3s; }
.end.on { opacity: 1; transform: none; }
.end.ok { --c: var(--green); } .end.bad { --c: var(--red); } .end.warn { --c: var(--orange); } .end.short { --c: var(--mesh); }
.eh { font-weight: 800; font-size: 0.76rem; color: var(--navy); margin-bottom: 0.15rem; }
.ed { font-size: 0.64rem; color: var(--muted); line-height: 1.4; }
.words { display: flex; gap: 0.6rem; justify-content: center; opacity: 0; transition: opacity 0.5s 0.8s; }
.words.on { opacity: 1; }
.words span { font-size: 0.68rem; background: var(--blue-soft); color: var(--navy); border-radius: 99px; padding: 0.15rem 0.6rem; }
</style>
