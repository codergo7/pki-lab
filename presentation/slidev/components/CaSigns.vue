<script setup lang="ts">
// How a CA signs. The slide needs `clicks: 5`.
//  1 the contents   2 hash → fingerprint   3 sign the fingerprint with the CA's private key
//  4 contents + signature = certificate   5 change one letter: a completely different fingerprint
// Real values: the live app.pki.lab leaf of 2026-12-12 (SHA-256 over its "to be signed" part, 444 bytes).
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const bad = computed(() => s.value >= 5)
</script>

<template>
  <div class="sg">
    <div class="line">
      <div class="box doc" :class="{ on: s >= 1, glued: s === 4 }">
        <small>contents, 444 bytes</small>
        <div><i>name</i><span :class="{ hit: bad }">{{ bad ? 'apq' : 'app' }}</span>.pki.lab</div>
        <div><i>key</i>🔓 server public</div>
        <div><i>dates</i>15:40:05 → 15:51:05</div>
        <div><i>issuer</i>PKI Lab Edge CA G1</div>
        <div><i>usage</i>serverAuth</div>
        <div v-if="s === 4" class="seal">✍️ 30:46:02:21:00:e0:b0…</div>
      </div>
      <div class="ar" :class="{ on: s >= 2 }">➜</div>
      <div class="box mach" :class="{ on: s >= 2, run: s === 2 || s === 5 }"><span class="gear">⚙️</span><b>SHA-256</b><small>no key, everybody can do it</small></div>
      <div class="ar" :class="{ on: s >= 2 }">➜</div>
      <div class="box dig" :class="{ on: s >= 2, bad }"><small>fingerprint, always 32 bytes</small><code :key="String(bad)">{{ bad ? '80d4c139 518b0b9e 9e27987d 588f5e4e …' : '7f076ca5 29f35d8c b9fa4793 ec41485e …' }}</code></div>
      <div class="ar" :class="{ on: s >= 3 && !bad }">➜</div>
      <div class="box sig" :class="{ on: s >= 3 && !bad }"><b>🔑 CA private</b><small>signs the fingerprint</small><code>30:46:02:21:00:e0:b0…</code></div>
    </div>

    <div class="say">
      <Transition name="pop" mode="out-in">
        <div :key="s">
          <template v-if="s === 0"><b>What does "the CA signs" mean?</b><p>Four small steps. Only one of them needs a secret.</p></template>
          <template v-else-if="s === 1"><b>① The CA writes the contents</b><p>Name and public key come from the CSR. Dates, issuer and usage come from the CA's own policy.</p></template>
          <template v-else-if="s === 2"><b>② It computes a fingerprint (a hash)</b><p>Any input, always 32 bytes out. The same input gives the same fingerprint. You cannot go back from the fingerprint to the input.</p></template>
          <template v-else-if="s === 3"><b>③ It signs the fingerprint with its private key</b><p>This is the only secret step, and the CA private key is the only key that can do it. Nothing is encrypted: the contents stay readable.</p></template>
          <template v-else-if="s === 4"><b>④ Contents + signature = the certificate</b><p>The signature is glued to the end. The server gets this file and can show it to everybody.</p></template>
          <template v-else><b>⑤ Change one letter: a completely different fingerprint</b><p>app → apq. The old signature belongs to the old fingerprint, so it no longer fits. And a new signature needs the CA private key.</p></template>
        </div>
      </Transition>
    </div>

    <div class="myth" :class="{ on: s >= 3 }"><span>You may hear "the CA encrypts the hash with its private key". A useful picture for RSA, but not how ECDSA works. Think <b>sign</b> and <b>verify</b>.</span></div>
  </div>
</template>

<style scoped>
.sg { display: flex; flex-direction: column; gap: 0.9rem; margin-top: 0.4rem; }
.line { display: grid; grid-template-columns: 12.4rem 1.2rem 7.2rem 1.2rem 11.6rem 1.2rem 1fr; gap: 0.35rem; align-items: center; min-height: 11.5rem; }
.box { background: #fff; border: 2px solid var(--navy); border-radius: 12px; padding: 0.55rem 0.6rem; opacity: 0.12; transform: scale(0.94); transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1.2); display: flex; flex-direction: column; gap: 0.2rem; }
.box.on { opacity: 1; transform: none; }
.box small { font-size: 0.6rem; color: var(--muted); }
.box b { font-size: 0.82rem; color: var(--navy); }
.box code { font-size: 0.64rem !important; line-height: 1.5; word-break: break-word; }
.doc { font: 600 0.66rem/1.5 'JetBrains Mono', monospace; color: var(--navy); }
.doc i { display: inline-block; width: 2.9rem; font-style: normal; font-weight: 500; color: var(--faint); }
.doc.glued { border-color: var(--root); box-shadow: 0 0 0 4px var(--root-soft); }
.seal { background: var(--root); color: #fff; border-radius: 6px; text-align: center; margin-top: 0.2rem; animation: glue 0.8s cubic-bezier(0.3, 1.4, 0.5, 1); }
@keyframes glue { from { transform: translateX(36rem); opacity: 0.4; } to { transform: none; opacity: 1; } }
.hit { background: var(--red); color: #fff; border-radius: 4px; padding: 0 0.15rem; }
.mach { text-align: center; align-items: center; background: var(--blue-soft); border-color: var(--blue); }
.gear { font-size: 1.7rem; line-height: 1.2; }
.run .gear { animation: spin 1.2s ease-in-out; }
@keyframes spin { to { transform: rotate(360deg); } }
.dig { border-color: var(--blue); }
.dig code { animation: flip 0.6s 0.5s backwards; }
.dig.bad { border-color: var(--red); } .dig.bad code { background: var(--red-soft); color: var(--red); }
@keyframes flip { from { opacity: 0; transform: translateY(-10px); } to { opacity: 1; transform: none; } }
.sig { border-color: var(--root); background: var(--root-soft); }
.sig b { color: #fff; background: var(--root); border-radius: 6px; padding: 0.15rem 0.4rem; text-align: center; }
.ar { text-align: center; color: var(--faint); opacity: 0.15; transition: opacity 0.4s; }
.ar.on { opacity: 1; color: var(--blue); }
.say { background: var(--navy); color: #e8ecf5; border-radius: 12px; padding: 0.7rem 1rem; min-height: 5rem; display: flex; align-items: center; }
.say b { color: #ffd479; font-size: 1rem; } .say p { margin: 0.15rem 0 0; font-size: 0.82rem; line-height: 1.45; }
.myth { font-size: 0.74rem; color: var(--muted); border-left: 4px solid #ffd479; padding-left: 0.7rem; opacity: 0; transition: opacity 0.5s 0.5s; }
.myth.on { opacity: 1; }
</style>
