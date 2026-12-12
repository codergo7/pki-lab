<script setup lang="ts">
// Quiz: which key do you use? Six cards, one flips per click. The slide needs `clicks: 6`.
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const q = [
  { q: 'You send Bob a secret.', a: '🔓 Bob\'s public key', w: 'Only Bob\'s private key opens it.', k: 'pub' },
  { q: 'You prove that you wrote a text.', a: '🔑 your private key', w: 'You sign. Everybody checks with your public key.', k: 'priv' },
  { q: 'The CA signs a certificate.', a: '🔑 the CA\'s private key', w: 'Not the server\'s key. The CA never sees that one.', k: 'priv' },
  { q: 'A browser checks a certificate.', a: '🔓 the CA\'s public key', w: 'From the trust store. No call to the CA.', k: 'pub' },
  { q: 'A server proves the certificate is its own.', a: '🔑 the server\'s private key', w: 'It signs the handshake (CertificateVerify).', k: 'priv' },
  { q: 'You download 1 GB over HTTPS.', a: '🔑 the session key', w: 'Symmetric, the same on both sides, and fast.', k: 'ses' },
]
</script>

<template>
  <div class="quiz">
    <div v-for="(c, i) in q" :key="c.q" class="qc" :class="{ flip: $clicks >= i + 1 }">
      <div class="inner">
        <div class="face front"><span>{{ i + 1 }}</span><b>{{ c.q }}</b><small>Which key?</small></div>
        <div class="face back" :class="c.k"><small>{{ c.q }}</small><b>{{ c.a }}</b><p>{{ c.w }}</p></div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.quiz { display: grid; grid-template-columns: repeat(3, 1fr); gap: 0.9rem; margin-top: 0.5rem; }
.qc { height: 10.4rem; perspective: 900px; }
.inner { position: relative; height: 100%; transform-style: preserve-3d; transition: transform 0.8s cubic-bezier(0.3, 0.9, 0.3, 1); }
.flip .inner { transform: rotateY(180deg); }
.face { position: absolute; inset: 0; backface-visibility: hidden; border-radius: 16px; padding: 0.9rem 1rem; display: flex; flex-direction: column; justify-content: center; align-items: center; text-align: center; gap: 0.35rem; }
.front { background: var(--navy); color: #fff; }
.front span { width: 1.8rem; height: 1.8rem; border-radius: 99px; background: #ffd479; color: var(--navy); display: grid; place-items: center; font-weight: 800; }
.front b { font-size: 1.02rem; line-height: 1.35; } .front small { color: #aeb7cc; }
.back { transform: rotateY(180deg); background: #fff; border: 3px solid var(--k); --k: var(--green); }
.back.priv { --k: var(--red); } .back.ses { --k: var(--mesh); }
.back b { font-size: 1.08rem; color: var(--k); } .back small { font-size: 0.7rem; color: var(--muted); } .back p { margin: 0; font-size: 0.78rem; color: var(--ink); line-height: 1.4; }
</style>
