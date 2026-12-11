<script setup lang="ts">
// The failure gallery: eight flip cards; mistake on the front, the real error on the back. The slide needs `clicks: 8`.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const cards = [
  { n: '1', t: 'Expired', ic: '⌛', o: 'certificate has expired (10)', g: 'current time … is after …', fix: 'Renewal must reach the server' },
  { n: '2', t: 'Wrong name', ic: '🏷', o: 'no alternative certificate subject name matches', g: 'valid for svc.pki.lab, not api.pki.lab', fix: 'Fix the SAN list. Never -k' },
  { n: '3', t: 'Missing intermediate', ic: '🧩', o: 'unable to get local issuer certificate (20)', g: 'signed by unknown authority', fix: 'Server sends the full chain' },
  { n: '4', t: 'Untrusted root', ic: '🏚', o: 'self-signed certificate in certificate chain (19)', g: 'signed by unknown authority', fix: 'Sending a root ≠ trusting it' },
  { n: '5', t: 'Wrong EKU', ic: '🔀', o: 'unsuitable certificate purpose (26)', g: 'incompatible key usage', fix: 'Gateway: alert unsupported certificate' },
  { n: '6', t: 'Clock skew', ic: '🕑', o: 'certificate is not yet valid (9)', g: 'current time … is before …', fix: 'NTP everywhere; issuers backdate' },
  { n: '7', t: 'No client cert', ic: '🚪', o: 'alert certificate required (116)', g: '—', fix: 'curl may say "Broken pipe": use s_client' },
  { n: '7b', t: 'Expired client cert', ic: '🎫', o: 'alert certificate expired', g: '—', fix: 'Gateway counter fail_verify_error +1' },
]
</script>

<template>
  <div class="fg">
    <div v-for="(c, i) in cards" :key="c.n" class="fcard" :class="{ flip: s >= i + 1, now: s === i + 1 }">
      <div class="in">
        <div class="front">
          <div class="ic">{{ c.ic }}</div>
          <div class="n">#{{ c.n }}</div>
          <div class="t">{{ c.t }}</div>
        </div>
        <div class="back">
          <div class="bt">{{ c.t }}</div>
          <div class="lab">OpenSSL / curl</div>
          <div class="err">{{ c.o }}</div>
          <div class="lab">Go</div>
          <div class="err go">{{ c.g }}</div>
          <div class="fix">{{ c.fix }}</div>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.fg { display: grid; grid-template-columns: repeat(4, 1fr); gap: 0.7rem; margin-top: 0.5rem; perspective: 1200px; }
.fcard { height: 9.6rem; }
.in { position: relative; width: 100%; height: 100%; transition: transform 0.75s cubic-bezier(0.3, 0.7, 0.2, 1.15); transform-style: preserve-3d; }
.fcard.flip .in { transform: rotateY(180deg); }
.fcard.now .in { box-shadow: 0 0 0 3px var(--red); border-radius: 14px; }
.front, .back { position: absolute; inset: 0; border-radius: 14px; backface-visibility: hidden; padding: 0.55rem 0.65rem; }
.front { background: linear-gradient(150deg, var(--navy), var(--navy-2)); color: #fff; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 0.2rem; }
.ic { font-size: 1.9rem; }
.n { font: 700 0.62rem 'JetBrains Mono', monospace; color: #ffd479; }
.t { font-weight: 800; font-size: 0.85rem; text-align: center; }
.back { background: #fff; border: 2px solid var(--red); transform: rotateY(180deg); display: flex; flex-direction: column; }
.bt { font-weight: 800; color: var(--navy); font-size: 0.72rem; margin-bottom: 0.15rem; }
.lab { font: 700 0.46rem 'JetBrains Mono', monospace; color: var(--faint); text-transform: uppercase; margin-top: 0.15rem; }
.err { font: 600 0.55rem/1.3 'JetBrains Mono', monospace; color: var(--red); }
.err.go { color: #b4502a; }
.fix { margin-top: auto; font-size: 0.56rem; font-weight: 700; color: var(--green); border-top: 1px dashed var(--line); padding-top: 0.2rem; }
</style>
