<script setup lang="ts">
// Beginner: the same four checks, six scenarios. The slide needs `clicks: 6`.
// Each click runs one scenario: the ball goes through the gates and stops where the check fails.
// Error lines are real: the lab's demo-failures run (curl 8 + OpenSSL 3.5), a local self-signed test, and
// the TLS 1.3 rule (RFC 8446 §4.4.3: a bad CertificateVerify ends the handshake with decrypt_error).
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)

const gates = [
  { ic: '🏛', t: 'Trusted issuer?', d: 'chain ends at a root in my trust store' },
  { ic: '🏷', t: 'Right name?', d: 'the name I called is in the SAN' },
  { ic: '📅', t: 'Valid now?', d: 'notBefore ≤ now ≤ notAfter' },
  { ic: '🔑', t: 'Holds the key?', d: 'CertificateVerify signature is correct' },
]
// stop: index of the failing gate, 4 = all passed
const sc = [
  { ic: '✅', t: 'Normal day', who: 'app.pki.lab, cert from our CA', stop: 4, out: '🔒 connected', kind: 'ok', fix: 'The goal: every check passes, on every connection.' },
  { ic: '😈', t: 'Self-signed impostor', who: 'attacker signs their own "app.pki.lab"', stop: 0, out: 'curl: (60) … self-signed certificate (18)', kind: 'bad', fix: 'The trust store is the gatekeeper. Keep it small, and know what is in it.' },
  { ic: '🏷', t: 'Wrong name', who: 'cert for svc.pki.lab, client called api.pki.lab', stop: 1, out: 'no alternative certificate subject name matches target hostname \'api.pki.lab\'', kind: 'bad', fix: 'Put every name the clients use in the SAN. Never "fix" it with curl -k.' },
  { ic: '⌛', t: 'Forgot to renew', who: 'the cert ended yesterday', stop: 2, out: 'certificate has expired (10)', kind: 'bad', fix: 'Automate renewal, and alert long before notAfter.' },
  { ic: '📋', t: 'Copied the cert', who: 'attacker has the cert, not the private key', stop: 3, out: 'no valid signature → alert decrypt_error (RFC 8446)', kind: 'bad', fix: 'A certificate is not a secret. The private key is.' },
  { ic: '🔓', t: 'Stolen private key', who: 'attacker has the cert AND the key', stop: 4, out: '🔒 "connected"… to the attacker. TLS cannot tell.', kind: 'warn', fix: 'Protect the key, keep lives short, be able to revoke. All four checks passed!' },
]
const cur = computed(() => (s.value >= 1 ? sc[s.value - 1] : null))
// the ball's resting position (0..4 gates), in % of the track
const ballLeft = computed(() => (cur.value ? `${cur.value.stop === 4 ? 107 : (cur.value.stop + 0.5) * 25}%` : '0%'))
</script>

<template>
  <div class="ts">
    <div class="track">
      <div class="start">client<br>gets a cert</div>
      <div class="gates">
        <div v-if="cur" :key="s" class="ball" :class="cur.kind" :style="{ '--to': ballLeft }" />
        <div v-for="(g, i) in gates" :key="g.t" class="gate"
          :class="{ pass: cur && (cur.stop > i), fail: cur && cur.stop === i }">
          <div class="gi">{{ g.ic }}</div>
          <div class="gt">{{ g.t }}</div>
          <div class="gd">{{ g.d }}</div>
          <div class="gs">{{ cur ? (cur.stop > i ? '✓' : cur.stop === i ? '✗' : '') : '' }}</div>
        </div>
      </div>
      <div class="end" :class="cur?.kind">{{ cur && cur.stop === 4 ? (cur.kind === 'warn' ? '⚠️' : '🔒') : '🏁' }}</div>
    </div>

    <div class="out" :class="cur?.kind">
      <Transition name="pop" mode="out-in">
        <div v-if="cur" :key="s" class="oi">
          <span class="big">{{ cur.ic }}</span>
          <div><b>{{ cur.t }}</b> · <span class="muted">{{ cur.who }}</span><br><span class="mono">{{ cur.out }}</span></div>
        </div>
        <div v-else class="oi muted">Same four checks, every time. Watch where each scenario stops.</div>
      </Transition>
      <Transition name="pop" mode="out-in">
        <div v-if="cur" :key="s" class="lesson"><small>lesson</small>{{ cur.fix }}</div>
      </Transition>
    </div>

    <div class="list">
      <div v-for="(x, i) in sc" :key="x.t" class="li" :class="[x.kind, { on: s >= i + 1, cur: s === i + 1 }]">
        <span>{{ x.ic }}</span>{{ x.t }}
      </div>
    </div>
  </div>
</template>

<style scoped>
.ts { display: flex; flex-direction: column; gap: 0.9rem; margin-top: 0.5rem; }
.track { position: relative; display: grid; grid-template-columns: 4.8rem 1fr 3rem; gap: 0.6rem; align-items: center; }
.start { margin-bottom: 1.6rem; font: 700 0.62rem 'JetBrains Mono', monospace; color: var(--navy); text-align: center; background: #fff; border: 2px solid var(--navy); border-radius: 10px; padding: 0.35rem 0.2rem; }
.gates { position: relative; display: grid; grid-template-columns: repeat(4, 1fr); gap: 0.7rem; margin-bottom: 1.6rem; }
.gates::after { content: ''; position: absolute; left: -9%; right: -9%; bottom: -1.05rem; border-bottom: 3px dashed var(--line); z-index: 0; }
.gate { position: relative; background: #fff; border: 2px solid var(--card-line); border-radius: 12px; padding: 0.8rem 0.5rem 0.8rem; text-align: center; transition: all 0.4s; }
.gate.pass { border-color: var(--green); background: var(--green-soft); }
.gate.fail { border-color: var(--red); background: var(--red-soft); animation: shake 0.5s 1.1s; }
.gi { font-size: 1.9rem; line-height: 1.2; }
.gt { font-weight: 800; font-size: 0.9rem; color: var(--navy); }
.gd { font-size: 0.64rem; color: var(--muted); line-height: 1.3; }
.gs { position: absolute; top: -0.6rem; right: -0.5rem; width: 1.4rem; height: 1.4rem; border-radius: 99px; display: grid; place-items: center; font-weight: 800; color: #fff; font-size: 0.8rem; transform: scale(0); transition: transform 0.3s 1s cubic-bezier(0.3, 1.6, 0.5, 1); }
.gate.pass .gs { background: var(--green); transform: scale(1); }
.gate.fail .gs { background: var(--red); transform: scale(1); }
.end { font-size: 2.2rem; margin-bottom: 1.6rem; text-align: center; }
.ball { position: absolute; z-index: 1; bottom: -1.5rem; left: 0; width: 0.9rem; height: 0.9rem; margin-left: -0.45rem; border-radius: 99px; background: var(--navy); box-shadow: 0 0 0 4px rgba(20, 33, 61, 0.15);
  animation: roll 1.1s cubic-bezier(0.5, 0, 0.3, 1) forwards; }
.ball.ok { background: var(--green); } .ball.bad { background: var(--red); } .ball.warn { background: var(--orange); }
@keyframes roll { from { left: -9%; } to { left: var(--to); } }
.out { display: grid; grid-template-columns: 1fr 17rem; gap: 1rem; align-items: center; min-height: 4.6rem; background: #fff; border: 1px solid var(--card-line); border-left: 6px solid var(--faint); border-radius: 12px; padding: 0.55rem 0.9rem; margin-top: 0.5rem; transition: border-color 0.4s; }
.out.ok { border-left-color: var(--green); } .out.bad { border-left-color: var(--red); } .out.warn { border-left-color: var(--orange); background: var(--orange-soft); }
.lesson { font-size: 0.78rem; font-weight: 600; color: var(--navy); background: #ffd479; border-radius: 10px; padding: 0.4rem 0.6rem; line-height: 1.35; }
.lesson small { display: block; font: 700 0.54rem 'JetBrains Mono', monospace; text-transform: uppercase; letter-spacing: 0.1em; color: var(--orange); }
.oi { display: flex; gap: 0.8rem; align-items: center; font-size: 0.82rem; color: var(--navy); }
.oi .big { font-size: 1.8rem; }
.oi .mono { font-size: 0.7rem; }
.out.bad .mono { color: var(--red); } .out.ok .mono { color: var(--green); } .out.warn .mono { color: var(--orange); font-weight: 700; }
.list { display: grid; grid-template-columns: repeat(6, 1fr); gap: 0.4rem; }
.li { font-size: 0.7rem; padding-top: 0.3rem !important; padding-bottom: 0.3rem !important; font-weight: 700; color: var(--navy); background: #fff; border: 1px solid var(--card-line); border-radius: 99px; padding: 0.2rem 0.4rem; text-align: center; opacity: 0.3; transition: all 0.3s; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.li span { margin-right: 0.2rem; }
.li.on { opacity: 1; }
.li.cur.ok { background: var(--green); color: #fff; } .li.cur.bad { background: var(--red); color: #fff; } .li.cur.warn { background: var(--orange); color: #fff; }
@keyframes shake { 0%, 100% { transform: none; } 25% { transform: translateX(-5px); } 75% { transform: translateX(5px); } }
</style>
