<script setup lang="ts">
// Beginner: a certificate is a signed ID card. The slide needs `clicks: 6`.
// Values are from the live app.pki.lab leaf (openssl x509 -text). One row per click: passport field ↔ certificate field. Click 6 stamps the issuer's signature.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const rows = [
  { p: '🧑 Name', c: 'Subject / SAN', v: 'Subject: (empty) · SAN DNS:app.pki.lab', why: 'who this is: the client compares the SAN with the name it called' },
  { p: '📷 Photo', c: 'Public key', v: 'EC P-256 04:a2:4c:20:b8:…', why: 'only the holder of the matching private key "fits the photo"' },
  { p: '📅 Valid until', c: 'Validity', v: '22:25:01 → 22:36:01 (our edge: minutes)', why: 'outside these dates, the card is worth nothing' },
  { p: '🏛 Issued by', c: 'Issuer', v: 'CN=PKI Lab Edge CA G1', why: 'which authority vouches for the name' },
  { p: '🛂 Valid for', c: 'Extensions', v: 'EKU serverAuth · CA:false', why: 'what it may be used for: a server, a client, a CA' },
  { p: '✒️ Stamp', c: 'Signature', v: 'ecdsa-with-SHA256 30:45:02:20:22:e8:…', why: 'the issuer signed all of the above with its private key' },
]
</script>

<template>
  <div class="ca">
    <div class="head">
      <div class="col passport">🛂 Passport</div>
      <div />
      <div class="col cert">📄 X.509 certificate</div>
      <div class="col why">what it means</div>
    </div>
    <div v-for="(r, i) in rows" :key="r.c" class="row" :class="{ on: s >= i + 1, cur: s === i + 1, sig: i === 5 }">
      <div class="p">{{ r.p }}</div>
      <div class="arr">⟷</div>
      <div class="c"><b>{{ r.c }}</b><span class="mono">{{ r.v }}</span></div>
      <div class="w">{{ r.why }}</div>
    </div>
    <div class="foot" :class="{ on: s >= 6 }">
      <span class="stampx">SIGNED · Edge CA G1</span>
      <span>The certificate is <b>public</b>: show it to everybody. Change one byte and the signature breaks.
        The <b>private key is not in it</b>.</span>
    </div>
  </div>
</template>

<style scoped>
.ca { display: flex; flex-direction: column; gap: 0.32rem; margin-top: 0.1rem; }
.head, .row { display: grid; grid-template-columns: 8.5rem 1.6rem 17rem 1fr; gap: 0.6rem; align-items: center; }
.col { font: 600 0.62rem 'JetBrains Mono', monospace; letter-spacing: 0.1em; text-transform: uppercase; color: var(--faint); }
.row { background: #fff; border: 1px solid var(--card-line); border-radius: 10px; padding: 0.3rem 0.6rem; opacity: 0.12; transform: translateX(-14px); transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1.2); }
.row.on { opacity: 1; transform: none; }
.row.cur { border-color: var(--blue); box-shadow: 0 0 0 2px var(--blue), 0 12px 24px -16px rgba(36, 89, 201, 0.7); }
.row.sig.cur { border-color: var(--root); box-shadow: 0 0 0 2px var(--root); }
.p { font-weight: 700; color: var(--navy); font-size: 0.82rem; }
.arr { color: var(--faint); text-align: center; }
.row.cur .arr { color: var(--blue); animation: pulse 1s infinite; }
.c { display: flex; flex-direction: column; font-size: 0.78rem; color: var(--navy); }
.c .mono { font-size: 0.64rem; color: var(--edge); }
.w { font-size: 0.72rem; color: var(--muted); }
.foot { display: flex; align-items: center; gap: 1rem; margin-top: 0.35rem; font-size: 0.8rem; opacity: 0; transition: opacity 0.5s 0.4s; }
.foot.on { opacity: 1; }
.stampx { flex: none; font: 800 0.72rem 'JetBrains Mono', monospace; letter-spacing: 0.08em; color: var(--root); border: 3px double var(--root); border-radius: 8px; padding: 0.3rem 0.6rem; transform: rotate(-8deg) scale(2); opacity: 0; }
.foot.on .stampx { animation: stampIn 0.45s 0.3s forwards cubic-bezier(0.3, 1.6, 0.5, 1); }
@keyframes stampIn { to { transform: rotate(-8deg) scale(1); opacity: 1; } }
@keyframes pulse { 50% { transform: scale(1.3); } }
</style>
