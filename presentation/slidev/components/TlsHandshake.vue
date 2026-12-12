<script setup lang="ts">
// Beginner: a TLS 1.3 handshake as a sequence diagram. The slide needs `clicks: 7`.
//  1 ClientHello (+ SNI, key share)   2 ServerHello: both now have the same session key, the rest is encrypted
//  3 Certificate (leaf + intermediate)   4 CertificateVerify: a signature with the private key
//  5 the client checks chain, name, dates   6 Finished, then application data
//  7 mTLS: the server also asks for a client certificate (the mesh does this on every call)
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)

type Msg = { at: number; dir: 'r' | 'l'; t: string; d: string; enc?: boolean; mtls?: boolean }
const msgs: Msg[] = [
  { at: 1, dir: 'r', t: 'ClientHello', d: 'TLS 1.3 · ciphers · SNI app.pki.lab · key share' },
  { at: 2, dir: 'l', t: 'ServerHello', d: 'key share → both compute the same session key' },
  { at: 7, dir: 'l', t: 'CertificateRequest', d: '"and who are you?"', enc: true, mtls: true },
  { at: 3, dir: 'l', t: 'Certificate', d: 'leaf + intermediate (not the root)', enc: true },
  { at: 4, dir: 'l', t: 'CertificateVerify', d: 'signature over the handshake, with the private key', enc: true },
  { at: 6, dir: 'l', t: 'Finished', d: '', enc: true },
  { at: 7, dir: 'r', t: 'Certificate + CertificateVerify', d: 'the client\'s own cert and signature', enc: true, mtls: true },
  { at: 6, dir: 'r', t: 'Finished', d: '', enc: true },
  { at: 6, dir: 'r', t: 'GET / HTTP/1.1  ⇄  200 OK', d: 'application data', enc: true },
]
const why = [
  ['Watch one handshake', 'TLS does three jobs: agree on a secret key, prove the server\'s identity, protect the data.'],
  ['① Hello', 'The client says what it can do, and which name it wants (SNI). It sends half of a key exchange (ECDHE).'],
  ['② A shared secret', 'The server sends the other half. Both sides now compute the same key: Eve saw both halves and still cannot. From here everything is encrypted 🔒.'],
  ['③ The ID card', 'The server sends its certificate and the intermediate. The client already has the root.'],
  ['④ Proof of the key', 'A certificate is public: anybody can copy it. This signature proves the server holds the matching private key.'],
  ['⑤ The client checks', 'Chain to a root in the trust store? Name in the SAN? Inside the dates? Usage serverAuth? One "no" and the handshake stops.'],
  ['⑥ Done', 'One round trip. The private key was used once, to sign. The data is protected with the fast shared key.'],
  ['⑦ Mutual TLS', 'The server also asks for a certificate, and checks it the same way. Now both sides know who the other is. The mesh does this on every call.'],
]
const cur = computed(() => why[Math.min(s.value, 7)])
</script>

<template>
  <div class="hs">
    <div class="seq">
      <div class="ends"><span>💻 client</span><span>🖥 server</span></div>
      <div class="lanes">
        <div class="life l" /><div class="life r" />
        <template v-for="(m, i) in msgs" :key="i">
          <div class="msg" :class="[m.dir, { on: s >= m.at, mtls: m.mtls, enc: m.enc, cur: s === m.at }]">
            <div class="arrowline"><span class="t">{{ m.t }}</span></div>
            <div v-if="m.d" class="d">{{ m.d }}</div>
          </div>
          <div v-if="i === 1" class="lockrow" :class="{ on: s >= 2 }"><span>🔒 encrypted from here (session key)</span></div>
        </template>
      </div>
      <div class="checks">
        <span class="lbl" :class="{ on: s >= 5 }">client checks:</span>
        <span v-for="(c, i) in ['chain → trusted root', 'name in SAN', 'dates OK', 'EKU serverAuth']" :key="c" class="ck" :class="{ on: s >= 5 }"
          :style="{ transitionDelay: s >= 5 ? `${0.3 + i * 0.25}s` : '0s' }">✓ {{ c }}</span>
      </div>
    </div>
    <div class="why" :class="{ mtls: s >= 7 }">
      <Transition name="pop" mode="out-in">
        <div :key="s">
          <div class="wt">{{ cur[0] }}</div>
          <p>{{ cur[1] }}</p>
        </div>
      </Transition>
    </div>
  </div>
</template>

<style scoped>
.hs { display: grid; grid-template-columns: 1fr 15rem; gap: 1.1rem; margin-top: 0.1rem; }
.seq { display: flex; flex-direction: column; }
.ends { display: flex; justify-content: space-between; font-weight: 800; color: var(--navy); font-size: 0.82rem; padding: 0 0.2rem; }
.ends span { background: #fff; border: 2px solid var(--navy); border-radius: 10px; padding: 0.15rem 0.6rem; }
.lanes { position: relative; padding: 0.4rem 3rem 0.3rem; display: flex; flex-direction: column; gap: 0.3rem; }
.life { position: absolute; top: 0; bottom: 0; width: 2px; background: repeating-linear-gradient(var(--faint) 0 5px, transparent 5px 10px); }
.life.l { left: 2.4rem; } .life.r { right: 2.4rem; }
.lockrow { position: relative; border-top: 2px solid var(--green); margin: 0.1rem -0.6rem; opacity: 0; transition: opacity 0.6s; }
.lockrow.on { opacity: 1; }
.lockrow span { position: absolute; right: 0; top: 0.1rem; font: 700 0.56rem 'JetBrains Mono', monospace; color: var(--green); }
.msg.enc.on { background: rgba(31, 138, 91, 0.06); border-radius: 4px; }
.msg { position: relative; max-height: 0; opacity: 0; overflow: hidden; transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1); }
.msg.on { max-height: 2.5rem; opacity: 1; }
.msg:not(.mtls) { max-height: 2.5rem; }
.msg:not(.on):not(.mtls) { opacity: 0.08; }
.arrowline { position: relative; height: 1.25rem; border-bottom: 2px solid var(--navy); }
.arrowline::after { content: ''; position: absolute; bottom: -6px; border: 5px solid transparent; }
.msg.r .arrowline::after { right: -2px; border-left: 9px solid var(--navy); }
.msg.l .arrowline::after { left: -2px; border-right: 9px solid var(--navy); }
.msg.on .arrowline { animation: draw 0.6s ease-out; }
.msg.r .arrowline { transform-origin: left; } .msg.l .arrowline { transform-origin: right; }
@keyframes draw { from { transform: scaleX(0); } to { transform: scaleX(1); } }
.t { position: absolute; left: 50%; transform: translateX(-50%); bottom: 1px; font: 700 0.72rem 'JetBrains Mono', monospace; color: var(--navy); white-space: nowrap; }
.d { text-align: center; font-size: 0.6rem; color: var(--muted); line-height: 1.3; }
.msg.mtls .arrowline { border-color: var(--mesh); }
.msg.mtls .t { color: var(--mesh); }
.msg.mtls.r .arrowline::after { border-left-color: var(--mesh); }
.msg.mtls.l .arrowline::after { border-right-color: var(--mesh); }
.msg.cur .t { background: #ffd479; border-radius: 4px; padding: 0 0.3rem; }
.checks { display: flex; gap: 0.35rem; align-items: center; justify-content: center; margin-top: 0.5rem; min-height: 1.3rem; }
.checks .lbl { font-size: 0.66rem; font-weight: 700; color: var(--navy); opacity: 0; transition: opacity 0.4s; }
.ck { font: 700 0.62rem 'JetBrains Mono', monospace; color: #fff; background: var(--green); border-radius: 6px; padding: 0.1rem 0.4rem; opacity: 0; transform: translateY(6px); transition: all 0.35s; }
.checks .on { opacity: 1; transform: none; }
.why { background: var(--navy); color: #e8ecf5; border-radius: 14px; padding: 0.9rem 1rem; align-self: stretch; transition: background 0.5s; }
.why.mtls { background: var(--mesh); }
.wt { font-weight: 800; font-size: 1.05rem; color: #ffd479; margin-bottom: 0.4rem; }
.why.mtls .wt { color: #fff; }
.why p { font-size: 0.8rem; line-height: 1.5; margin: 0; }
</style>
