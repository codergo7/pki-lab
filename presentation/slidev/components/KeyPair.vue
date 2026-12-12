<script setup lang="ts">
// Beginner: a key pair, and the two things it does. The slide needs `clicks: 6`.
//  1 Bob makes a key pair   2 the public key goes to everybody (Alice and Eve)
//  3 ENCRYPT: Alice locks a message with Bob's public key; Eve sees noise   4 only Bob's private key opens it
//  5 SIGN: Bob signs with his private key; Alice checks with the public key   6 Eve changes one byte: the check fails
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)

const mode = computed(() => (s.value >= 5 ? 'sign' : s.value >= 3 ? 'enc' : s.value >= 1 ? 'keys' : ''))
const pkt = computed(() => {
  switch (s.value) {
    case 2: return { dir: 'left', cls: 'pub', text: '🔓 Bob\'s public key' }
    case 3: return { dir: 'right', cls: 'enc', text: '🔒 x9#Qa!7f…' }
    case 4: return { dir: 'right', cls: 'enc', text: '🔒 x9#Qa!7f…', done: true }
    case 5: return { dir: 'left', cls: 'sig', text: '"pay Alice 10 €" ✍' }
    case 6: return { dir: 'left', cls: 'bad', text: '"pay Eve 1000 €" ✍' }
    default: return null
  }
})
const eve = computed(() =>
  s.value >= 6 ? 'changes the text on the way …' : s.value >= 5 ? '"pay Alice 10 €" (readable, but she cannot sign)' : s.value >= 3 ? 'x9#Qa!7f… (noise)' : s.value >= 2 ? 'the public key (that is fine)' : '…')
</script>

<template>
  <div class="kp">
    <div class="stage">
      <!-- Alice -->
      <div class="actor">
        <div class="face">👩</div>
        <div class="nm">Alice</div>
        <Transition name="pop"><div v-if="s >= 2" class="have pub">🔓 Bob's public key</div></Transition>
        <Transition name="pop"><div v-if="s >= 3 && s < 5" class="note">writes "hello Bob"<br>locks it with 🔓</div></Transition>
        <Transition name="pop">
          <div v-if="s >= 5" class="verdict" :class="s >= 6 ? 'no' : 'yes'">
            {{ s >= 6 ? '✗ signature does not match' : '✓ really from Bob, not changed' }}
          </div>
        </Transition>
      </div>

      <!-- the wire -->
      <div class="mid">
        <div class="mode" :class="mode">
          <template v-if="mode === 'enc'">Scenario A · <b>Encrypt</b>: only the owner can read</template>
          <template v-else-if="mode === 'sign'">Scenario B · <b>Sign</b>: everybody can check</template>
          <template v-else-if="mode === 'keys'">Two keys, made together, mathematically linked</template>
          <template v-else>&nbsp;</template>
        </div>
        <div class="wire">
          <div v-if="pkt" :key="s" class="pkt" :class="[pkt.cls, pkt.dir, { done: pkt.done }]">{{ pkt.text }}</div>
        </div>
        <div class="eve" :class="{ on: s >= 2 }">
          <span class="face sm">🕵️</span>
          <div><b>Eve listens on the network</b><br><span class="mono">{{ eve }}</span></div>
        </div>
      </div>

      <!-- Bob -->
      <div class="actor">
        <div class="face">🧔</div>
        <div class="nm">Bob</div>
        <Transition name="pop">
          <div v-if="s >= 1" class="keys">
            <div class="have priv">🔑 private key<small>never leaves Bob</small></div>
            <div class="have pub">🔓 public key<small>give it to everybody</small></div>
          </div>
        </Transition>
        <Transition name="pop"><div v-if="s === 4" class="verdict yes">🔑 opens it: "hello Bob"</div></Transition>
        <Transition name="pop"><div v-if="s >= 5" class="note">signs with 🔑</div></Transition>
      </div>
    </div>

    <div class="rules">
      <div class="rule" :class="{ on: s >= 3 }"><span class="k pub">🔓 public</span> locks (encrypts) and <b>checks</b> signatures</div>
      <div class="rule" :class="{ on: s >= 4 }"><span class="k priv">🔑 private</span> unlocks (decrypts) and <b>makes</b> signatures</div>
      <div class="rule wide" :class="{ on: s >= 6 }">From the public key you cannot compute the private key. <b>Lose the private key, lose the identity.</b></div>
    </div>
  </div>
</template>

<style scoped>
.kp { display: flex; flex-direction: column; gap: 0.7rem; margin-top: 0.2rem; }
.stage { display: grid; grid-template-columns: 11rem 1fr 11rem; gap: 1rem; align-items: start; min-height: 15.5rem; }
.actor { display: flex; flex-direction: column; align-items: center; gap: 0.35rem; text-align: center; }
.face { font-size: 2.6rem; line-height: 1; }
.face.sm { font-size: 1.6rem; }
.nm { font-weight: 800; color: var(--navy); }
.keys { display: flex; flex-direction: column; gap: 0.3rem; width: 100%; }
.have { border-radius: 10px; padding: 0.3rem 0.5rem; font-weight: 700; font-size: 0.74rem; width: 100%; }
.have small { display: block; font-weight: 500; font-size: 0.58rem; opacity: 0.85; }
.have.pub { background: var(--green-soft); color: var(--green); border: 1.5px solid var(--green); }
.have.priv { background: var(--red-soft); color: var(--red); border: 1.5px solid var(--red); box-shadow: 0 0 0 4px rgba(192, 53, 43, 0.08); }
.note { font-size: 0.66rem; color: var(--muted); }
.verdict { font-weight: 800; font-size: 0.72rem; border-radius: 10px; padding: 0.3rem 0.5rem; width: 100%; }
.verdict.yes { background: var(--green); color: #fff; }
.verdict.no { background: var(--red); color: #fff; animation: shake 0.5s 0.9s; }
.mid { display: flex; flex-direction: column; gap: 0.6rem; padding-top: 0.6rem; }
.mode { text-align: center; font-size: 0.8rem; color: var(--navy); border-radius: 99px; padding: 0.25rem 0.8rem; transition: all 0.4s; }
.mode.keys { background: var(--blue-soft); }
.mode.enc { background: var(--blue-soft); color: var(--blue); }
.mode.sign { background: var(--orange-soft); color: var(--orange); }
.wire { position: relative; height: 3rem; border-bottom: 3px dashed var(--line); margin: 0.4rem 0; }
.pkt { position: absolute; top: 0.6rem; white-space: nowrap; font: 700 0.74rem 'JetBrains Mono', monospace; padding: 0.3rem 0.6rem; border-radius: 8px;
  box-shadow: 0 8px 20px -10px rgba(20, 33, 61, 0.5); animation-duration: 1.3s; animation-fill-mode: forwards; animation-timing-function: cubic-bezier(0.4, 0, 0.2, 1); }
.pkt.right { animation-name: toRight; }
.pkt.left { animation-name: toLeft; }
.pkt.done { animation: none; left: calc(100% - 10rem); opacity: 0.35; }
.pkt.pub { background: var(--green-soft); color: var(--green); }
.pkt.enc { background: var(--navy); color: #fff; }
.pkt.sig { background: var(--orange-soft); color: var(--orange); }
.pkt.bad { background: var(--red-soft); color: var(--red); }
@keyframes toRight { from { left: 0; } to { left: calc(100% - 10rem); } }
@keyframes toLeft { from { left: calc(100% - 10rem); } to { left: 0; } }
.eve { display: flex; gap: 0.6rem; align-items: center; background: #fff; border: 1px dashed var(--faint); border-radius: 12px; padding: 0.45rem 0.7rem; font-size: 0.68rem; color: var(--muted);
  opacity: 0.25; transition: opacity 0.4s; }
.eve.on { opacity: 1; }
.eve .mono { font-size: 0.64rem; color: var(--navy); }
.rules { display: grid; grid-template-columns: 1fr 1fr; gap: 0.5rem; }
.rule { background: #fff; border: 1px solid var(--card-line); border-radius: 10px; padding: 0.4rem 0.7rem; font-size: 0.76rem; opacity: 0; transform: translateY(8px); transition: all 0.45s; }
.rule.on { opacity: 1; transform: none; }
.rule.wide { grid-column: 1 / -1; background: var(--navy); color: #fff; text-align: center; }
.k { font: 700 0.7rem 'JetBrains Mono', monospace; border-radius: 6px; padding: 0.05rem 0.4rem; margin-right: 0.3rem; }
.k.pub { background: var(--green-soft); color: var(--green); }
.k.priv { background: var(--red-soft); color: var(--red); }
@keyframes shake { 0%, 100% { transform: none; } 25% { transform: translateX(-5px); } 75% { transform: translateX(5px); } }
</style>
