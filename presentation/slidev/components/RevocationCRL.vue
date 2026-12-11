<script setup lang="ts">
// Revocation: it only helps a client that asks. The slide needs `clicks: 5`.
//  1 lego revokes the cert; step-ca adds the serial to the CRL   2 plain curl: still 200
//  3 curl --crlfile: revoked (23)   4 the real defence: 10-minute certs (timeline)   5 the gotcha: CRL scope (44)
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
</script>

<template>
  <div class="rv">
    <div class="top">
      <div class="box ca">
        <div class="h">step-ca</div>
        <div class="crl" :class="{ on: s >= 1 }">
          <div class="ch">CRL · Edge CA</div>
          <div class="sr">B97AE44D35193BED… · reason 4: superseded</div>
        </div>
      </div>
      <div class="arrow" :class="{ on: s >= 1 }">
        <span class="mono">lego certificates revoke --reason 4</span>
      </div>
      <div class="box leaf" :class="{ dead: s >= 1 }">
        <div class="h">app.pki.lab</div>
        <div class="mono sm">Edge CA · 10 min</div>
        <div class="x">REVOKED</div>
      </div>
    </div>
    <div class="clients">
      <div class="cl" :class="{ on: s >= 2 }">
        <div class="mono cmd">curl --cacert root.crt https://app.pki.lab/lb</div>
        <div class="r"><span class="stamp warn">200</span> curl never looks at the CRL</div>
      </div>
      <div class="cl" :class="{ on: s >= 3 }">
        <div class="mono cmd">curl … --crlfile crl.pem https://app.pki.lab/lb</div>
        <div class="r"><span class="stamp ok">certificate revoked (23)</span> only when asked</div>
      </div>
    </div>
    <div class="tl" :class="{ on: s >= 4 }">
      <div class="lbl">the real defence: short lives</div>
      <div class="bar">
        <span v-for="i in 6" :key="i" class="cert" :style="{ left: `${(i - 1) * 16}%`, animationDelay: `${i * 0.18}s` }">10′</span>
        <span class="leak" style="left: 37%">🔑 leak</span>
        <span class="end" style="left: 48%">risk ends at next renewal</span>
      </div>
    </div>
    <div class="gotcha" :class="{ on: s >= 5 }">
      <span class="stamp bad">different CRL scope (44)</span><br>
      OpenSSL refused our CRL: its Issuing Distribution Point (<span class="mono">https://ca.pki.lab/1.0/crl</span>) did not match the cert,
      which had no CDP. Fix: <span class="mono">idpURL</span> with :9000 + CDP in the leaf template.
    </div>
  </div>
</template>

<style scoped>
.rv { margin-top: 0.3rem; display: flex; flex-direction: column; gap: 0.55rem; }
.top { display: grid; grid-template-columns: 13rem 1fr 11rem; align-items: center; gap: 0.6rem; }
.box { background: #fff; border-radius: 12px; padding: 0.5rem 0.7rem; border: 2px solid var(--edge); position: relative; overflow: hidden; }
.h { font-weight: 800; color: var(--navy); font-size: 0.85rem; }
.sm { font-size: 0.55rem; color: var(--muted); }
.crl { margin-top: 0.3rem; background: var(--paper); border-radius: 8px; padding: 0.3rem 0.4rem; font: 0.56rem 'JetBrains Mono', monospace; }
.ch { font-weight: 700; color: var(--edge); }
.sr { color: var(--red); max-height: 0; overflow: hidden; transition: max-height 0.5s 0.9s; }
.crl.on .sr { max-height: 2em; }
.arrow { position: relative; height: 3px; background: var(--line); text-align: center; }
.arrow span { position: absolute; top: -1.4rem; left: 0; right: 0; font-size: 0.55rem; color: var(--muted); }
.arrow::after { content: ''; position: absolute; top: -5px; right: 100%; width: 12px; height: 12px; border-radius: 99px; background: var(--red); opacity: 0; }
.arrow.on::after { animation: back 1s ease-in forwards; }
@keyframes back { 0% { right: 0; opacity: 1; } 100% { right: calc(100% - 12px); opacity: 1; } }
.x { position: absolute; inset: 0; display: grid; place-items: center; font-weight: 900; color: var(--red); font-size: 1.1rem; letter-spacing: 0.1em;
  transform: rotate(-12deg) scale(2.4); opacity: 0; border: 3px solid var(--red); border-radius: 12px; }
.leaf.dead .x { animation: stampin 0.45s 0.4s cubic-bezier(0.2, 0.8, 0.3, 1.3) forwards; }
@keyframes stampin { to { transform: rotate(-12deg) scale(1); opacity: 0.9; } }
.clients { display: grid; grid-template-columns: 1fr 1fr; gap: 0.6rem; }
.cl { background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.45rem 0.7rem; opacity: 0; transform: translateY(12px); transition: all 0.45s; }
.cl.on { opacity: 1; transform: none; }
.cmd { font-size: 0.56rem; color: var(--navy); background: var(--paper); border-radius: 6px; padding: 0.2rem 0.4rem; }
.r { font-size: 0.66rem; color: var(--muted); margin-top: 0.3rem; }
.r .stamp { font-size: 0.6rem; margin-right: 0.5rem; }
.tl { background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.45rem 0.7rem; opacity: 0; transition: opacity 0.5s; }
.tl.on { opacity: 1; }
.lbl { font: 700 0.6rem 'JetBrains Mono', monospace; color: var(--faint); text-transform: uppercase; }
.bar { position: relative; height: 2.6rem; margin-top: 0.25rem; }
.cert { position: absolute; top: 0.2rem; width: 15%; height: 1.1rem; border-radius: 6px; background: var(--edge-soft); border: 1.5px solid var(--edge); color: var(--edge);
  font: 700 0.55rem/1rem 'JetBrains Mono', monospace; text-align: center; opacity: 0; }
.tl.on .cert { animation: grow 0.4s forwards; }
@keyframes grow { from { opacity: 0; transform: scaleX(0); transform-origin: left; } to { opacity: 1; transform: none; } }
.leak { position: absolute; top: 1.45rem; font-size: 0.6rem; font-weight: 800; color: var(--red); }
.end { position: absolute; top: 1.5rem; font-size: 0.58rem; font-weight: 700; color: var(--green); }
.gotcha { font-size: 0.66rem; background: var(--red-soft); border-radius: 12px; padding: 0.45rem 0.7rem; opacity: 0; transform: translateY(10px); transition: all 0.45s; line-height: 1.5; }
.gotcha.on { opacity: 1; transform: none; }
.gotcha .stamp { font-size: 0.58rem; margin: 0 0.5rem 0.25rem 0; }
</style>
