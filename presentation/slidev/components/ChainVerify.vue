<script setup lang="ts">
// How a client builds and checks a chain. The slide needs `clicks: 6`.
//  1 the leaf   2 signed by the intermediate   3 ... signed by the root in the trust store
//  4 the six checks tick one by one   5 who sends what   6 the intermediate is missing: chain breaks
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const checks = [
  ['Signatures', 'leaf ← Edge CA G1 ← Root R1'],
  ['Validity', 'now is inside notBefore … notAfter'],
  ['Name', 'app.pki.lab is in the SAN (the CN is ignored)'],
  ['EKU', 'serverAuth, on the leaf and the intermediate'],
  ['Name constraints', 'Edge CA may only sign *.pki.lab'],
  ['Path length', 'pathlen:0: no CA below the intermediate'],
]
</script>

<template>
  <div class="cv">
    <div class="chain">
      <div class="crt leaf" :class="{ on: s >= 1, broken: s >= 6 }">
        <div class="hd ca-edge">leaf · app.pki.lab</div>
        <div class="f"><span>SAN</span>DNS:app.pki.lab</div>
        <div class="f"><span>EKU</span>serverAuth</div>
        <div class="f"><span>valid</span>10 minutes</div>
        <div class="f"><span>issuer</span>PKI Lab Edge CA G1</div>
      </div>
      <div class="arrow" :class="{ on: s >= 2, broken: s >= 6 }"><span>signed by</span></div>
      <div class="crt int" :class="{ on: s >= 2, gone: s >= 6 }">
        <div class="hd ca-edge">intermediate · Edge CA G1</div>
        <div class="f"><span>CA</span>true, pathlen:0</div>
        <div class="f"><span>NC</span>permitted DNS:pki.lab</div>
        <div class="f"><span>EKU</span>serverAuth</div>
      </div>
      <div class="arrow" :class="{ on: s >= 3, broken: s >= 6 }"><span>signed by</span></div>
      <div class="crt root" :class="{ on: s >= 3 }">
        <div class="hd ca-root">root · Root CA R1</div>
        <div class="f"><span>self-signed</span>10 years, offline</div>
        <div class="store">in the client's trust store</div>
      </div>
      <div class="who" :class="{ on: s >= 5 && s < 6 }">
        <div class="b srv">the server sends these two</div>
        <div class="b cli">the client already has this one</div>
      </div>
      <div class="boom" :class="{ on: s >= 6 }">
        <div class="mono">curl: (60) unable to get local issuer certificate</div>
        <div class="mono">Go: x509: certificate signed by unknown authority</div>
      </div>
    </div>
    <div class="checks">
      <div v-for="(c, i) in checks" :key="i" class="ck" :class="{ on: s >= 4, bad: s >= 6 && i === 0 }" :style="{ transitionDelay: s === 4 ? `${i * 0.28}s` : '0s' }">
        <span class="tick">{{ s >= 6 && i === 0 ? '✘' : '✔' }}</span>
        <div><b>{{ c[0] }}</b><div class="d">{{ c[1] }}</div></div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cv { display: grid; grid-template-columns: 1.55fr 1fr; gap: 1.4rem; margin-top: 0.4rem; }
.chain { display: flex; flex-direction: column; align-items: stretch; position: relative; }
.crt { background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.55rem 0.8rem; box-shadow: 0 8px 24px -16px rgba(20,33,61,.35);
  opacity: 0; transform: translateX(-30px) scale(0.96); transition: all 0.6s cubic-bezier(0.2, 0.8, 0.2, 1.1); }
.crt.on { opacity: 1; transform: none; }
.crt.leaf { border-left: 5px solid var(--edge); }
.crt.int { border-left: 5px solid var(--edge); margin-left: 2.2rem; }
.crt.root { border-left: 5px solid var(--root); margin-left: 4.4rem; background: var(--root-soft); }
.crt.gone { position: relative; background: transparent; box-shadow: none; border: 2px dashed var(--red); border-left-width: 5px; animation: shake 0.5s; }
.crt.gone > * { opacity: 0.15; filter: grayscale(1); transition: opacity 0.5s; }
.crt.gone::after { content: 'NOT SENT by the server'; position: absolute; inset: 0; display: grid; place-items: center;
  font: 800 0.8rem 'JetBrains Mono', monospace; color: var(--red); letter-spacing: 0.08em; }
@keyframes shake { 0%, 100% { transform: none; } 25% { transform: translateX(-6px); } 50% { transform: translateX(6px); } 75% { transform: translateX(-3px); } }
.crt.broken { box-shadow: 0 0 0 2px var(--red); }
.hd { font: 700 0.72rem 'JetBrains Mono', monospace; margin-bottom: 0.2rem; }
.f { font: 0.66rem/1.45 'JetBrains Mono', monospace; color: var(--ink); }
.f span { display: inline-block; width: 5.2rem; color: var(--faint); }
.store { margin-top: 0.3rem; font: 700 0.6rem 'JetBrains Mono', monospace; color: var(--root); }
.arrow { height: 1.4rem; margin-left: 2.6rem; border-left: 2px dashed #b9c2d6; position: relative; opacity: 0; transition: all 0.5s 0.2s; }
.arrow.on { opacity: 1; }
.arrow.broken { border-color: var(--red); }
.arrow span { position: absolute; left: 0.5rem; top: 0.2rem; font: 600 0.56rem 'JetBrains Mono', monospace; color: var(--faint); }
.who { position: absolute; right: -0.6rem; top: 0; bottom: 0; width: 8.5rem; opacity: 0; transition: opacity 0.5s; pointer-events: none; }
.who.on { opacity: 1; }
.who .b { position: absolute; right: 0; font: 700 0.6rem 'JetBrains Mono', monospace; padding: 0.3rem 0.45rem; border-radius: 8px; text-align: right; }
.who .srv { top: 1.2rem; color: var(--edge); background: var(--edge-soft); }
.who .cli { bottom: 1rem; color: var(--root); background: var(--root-soft); }
.boom { margin-top: 0.7rem; background: var(--red-soft); color: var(--red); border-radius: 10px; padding: 0.5rem 0.7rem; font-size: 0.64rem;
  opacity: 0; transform: scale(0.9); transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1.3); }
.boom.on { opacity: 1; transform: none; }
.checks { display: flex; flex-direction: column; gap: 0.45rem; }
.ck { display: flex; gap: 0.55rem; align-items: flex-start; background: #fff; border: 1px solid var(--card-line); border-radius: 10px; padding: 0.4rem 0.6rem;
  opacity: 0.25; transform: translateX(14px); transition: all 0.45s cubic-bezier(0.2, 0.8, 0.2, 1); }
.ck.on { opacity: 1; transform: none; }
.ck.bad { border-color: var(--red); background: var(--red-soft); }
.tick { width: 1.3rem; height: 1.3rem; border-radius: 99px; background: var(--green-soft); color: var(--green); display: grid; place-items: center; font-weight: 800; font-size: 0.75rem; flex: none; }
.ck.bad .tick { background: var(--red); color: #fff; }
.ck b { font-size: 0.78rem; color: var(--navy); }
.ck .d { font-size: 0.64rem; color: var(--muted); }
</style>
