<script setup lang="ts">
// How a client verifies a certificate's signature. The slide needs `clicks: 6`.
//  1 split the cert   2 hash the contents again   3 verify with the CA's public key: OK
//  4 changed name → fails   5 a fake CA with the same name → fails   6 where the CA public key comes from: the chain
// Real results with the live leaf (2026-12-12): `openssl dgst -verify` and `openssl verify`.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const tampered = computed(() => s.value === 4)
const fake = computed(() => s.value === 5)
const verdict = computed(() => (s.value < 3 ? '' : tampered.value || fake.value ? 'no' : 'ok'))
const text = computed(() => [
  ['The client has the certificate and a trust store', 'No secret is needed, and no call to the CA.'],
  ['① Split the certificate', 'The contents on one side, the CA\'s signature on the other.'],
  ['② Compute the fingerprint again', 'The client does the same SHA-256 as the CA did. It does not trust a fingerprint from somebody else.'],
  ['③ Ask the question: do these three fit together?', 'Fingerprint + signature + CA public key. Yes: the holder of the CA private key signed exactly these contents.'],
  ['④ Scenario: somebody changed the name', 'The contents give a new fingerprint. The old signature does not fit. "certificate signature failure".'],
  ['⑤ Scenario: a fake CA with the same name', 'Anybody can create a CA called "PKI Lab Edge CA G1". But its key is another key. The name of the issuer proves nothing, the key does.'],
  ['⑥ And who says this CA public key is real?', 'It sits in the CA\'s own certificate, which the root signed. Same check again, one level up. The root is the end: it is in the trust store because somebody put it there.'],
][Math.min(s.value, 6)])
</script>

<template>
  <div class="vf">
    <Transition name="pop" mode="out-in">
      <div v-if="s < 6" key="m" class="grid3">
        <div class="col">
          <div class="box" :class="{ on: s >= 1, bad: tampered }"><small>contents</small><code>name=<span :class="{ hit: tampered }">{{ tampered ? 'apq' : 'app' }}</span>.pki.lab · 🔓 server<br>15:40:05 → 15:51:05</code></div>
          <div class="box gold" :class="{ on: s >= 1, bad: fake }"><small>signature</small><code>{{ fake ? '✍️ by the FAKE "PKI Lab Edge CA G1"' : '✍️ 30:46:02:21:00:e0:b0…' }}</code></div>
          <div class="box gold" :class="{ on: s >= 3 }"><small>from the CA's certificate</small><code>🔓 real Edge CA public key</code></div>
        </div>
        <div class="col mid">
          <div class="box blue" :class="{ on: s >= 2, bad: tampered }"><b>⚙️ SHA-256</b><code :key="String(tampered)">{{ tampered ? '80d4c139 518b0b9e …' : '7f076ca5 29f35d8c …' }}</code></div>
          <div class="pipe" :class="{ on: s >= 3 }"><i /><i /><i /></div>
        </div>
        <div class="lamp" :key="s" :class="verdict">
          <div class="bulb">{{ verdict === 'ok' ? '✓' : verdict === 'no' ? '✗' : '?' }}</div>
          <b>verify</b>
          <code>{{ verdict === 'ok' ? 'Verified OK' : tampered ? 'error 7: certificate signature failure' : fake ? 'error 20: unable to get local issuer certificate' : 'fingerprint + signature + 🔓' }}</code>
        </div>
      </div>
      <div v-else key="c" class="climb">
        <div class="lv"><span class="ic">📄</span><div><b>app.pki.lab</b><small>signed by the Edge CA</small></div></div>
        <div class="up"><code>✓ checked with 🔓 Edge CA</code>➜</div>
        <div class="lv e"><span class="ic">🏢</span><div><b>Edge CA G1</b><small>signed by the root</small></div></div>
        <div class="up"><code>✓ checked with 🔓 Root</code>➜</div>
        <div class="lv r"><span class="ic">🏛</span><div><b>Root R1</b><small>signed by itself</small></div></div>
        <div class="up"><code>is it in here?</code>➜</div>
        <div class="lv t"><span class="ic">🗄</span><div><b>trust store</b><small>somebody decided this</small></div></div>
      </div>
    </Transition>
    <div class="say" :class="verdict"><Transition name="pop" mode="out-in"><div :key="s"><b>{{ text[0] }}</b><p>{{ text[1] }}</p></div></Transition></div>
    <div class="not" :class="{ on: s >= 3 }">
      A correct signature says "this CA signed it". The client still checks <span>the name</span><span>the dates</span><span>the usage</span><span>who holds the private key</span>
    </div>
  </div>
</template>

<style scoped>
.vf { display: flex; flex-direction: column; gap: 0.8rem; margin-top: 0.3rem; }
.grid3 { display: grid; grid-template-columns: 1.15fr 1fr 1fr; gap: 1.2rem; align-items: center; height: 13.5rem; }
.col { display: flex; flex-direction: column; gap: 0.6rem; }
.mid { gap: 1rem; }
.box { background: #fff; border: 2px solid var(--navy); border-radius: 12px; padding: 0.45rem 0.7rem; opacity: 0.12; transform: translateX(-12px); transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1.2); display: flex; flex-direction: column; gap: 0.15rem; }
.box.on { opacity: 1; transform: none; }
.box small { font-size: 0.6rem; color: var(--muted); }
.box code { font-size: 0.66rem !important; background: none !important; padding: 0 !important; line-height: 1.5; }
.box b { font-size: 0.84rem; color: var(--navy); }
.gold { border-color: var(--root); background: var(--root-soft); }
.blue { border-color: var(--blue); background: var(--blue-soft); }
.box.bad { border-color: var(--red); background: var(--red-soft); }
.hit { background: var(--red); color: #fff; border-radius: 4px; padding: 0 0.15rem; }
.pipe { display: flex; flex-direction: column; gap: 1.1rem; opacity: 0; transition: opacity 0.4s; padding-top: 0.4rem; }
.pipe.on { opacity: 1; }
.pipe i { height: 5px; border-radius: 9px; background: linear-gradient(90deg, transparent 0 35%, var(--root) 35% 65%, transparent 65%) 0 0 / 60px 100%; animation: run 0.8s linear infinite; }
@keyframes run { to { background-position: 60px 0; } }
.lamp { text-align: center; border: 3px dashed var(--faint); border-radius: 18px; padding: 0.8rem; display: flex; flex-direction: column; align-items: center; gap: 0.35rem; }
.lamp code { font-size: 0.64rem !important; }
.bulb { width: 4rem; height: 4rem; border-radius: 99px; display: grid; place-items: center; font-size: 2.2rem; font-weight: 800; color: #fff; background: var(--faint); }
.lamp.ok { border: 3px solid var(--green); background: var(--green-soft); } .lamp.ok .bulb { background: var(--green); animation: on 0.7s 0.4s backwards; }
.lamp.no { border: 3px solid var(--red); background: var(--red-soft); } .lamp.no .bulb { background: var(--red); animation: on 0.7s 0.4s backwards; }
@keyframes on { 0% { transform: scale(0.3); opacity: 0; } 60% { transform: scale(1.2); } 100% { transform: none; opacity: 1; } }
.climb { display: flex; align-items: center; height: 13.5rem; gap: 0.5rem; }
.lv { flex: 1; text-align: center; background: #fff; border: 2px solid var(--blue); border-radius: 14px; padding: 0.7rem 0.3rem; animation: rise 0.5s backwards; }
.lv.e { border-color: var(--edge); animation-delay: 0.5s; } .lv.r { border-color: var(--root); background: var(--root-soft); animation-delay: 1s; } .lv.t { border-color: var(--green); background: var(--green-soft); animation-delay: 1.5s; }
.lv .ic { font-size: 1.8rem; } .lv b { display: block; font-size: 0.82rem; color: var(--navy); } .lv small { font-size: 0.62rem; color: var(--muted); }
.up { flex: none; width: 5.2rem; text-align: center; color: var(--green); font-size: 1.1rem; display: flex; flex-direction: column; gap: 0.2rem; animation: rise 0.5s 0.3s backwards; }
.up code { font-size: 0.56rem !important; line-height: 1.4; background: none !important; padding: 0 !important; }
@keyframes rise { from { opacity: 0; transform: translateY(16px); } to { opacity: 1; transform: none; } }
.say { background: var(--navy); color: #e8ecf5; border-radius: 12px; padding: 0.7rem 1rem; min-height: 5rem; display: flex; align-items: center; transition: background 0.4s; }
.say.ok { background: #14603f; } .say.no { background: #7d221b; }
.say b { color: #ffd479; font-size: 1rem; } .say p { margin: 0.15rem 0 0; font-size: 0.82rem; line-height: 1.45; }
.not { font-size: 0.74rem; color: var(--muted); opacity: 0; transition: opacity 0.5s 0.6s; }
.not.on { opacity: 1; }
.not span { font-weight: 700; color: var(--navy); background: #ffd479; border-radius: 99px; padding: 0.1rem 0.5rem; margin-left: 0.35rem; }
</style>
