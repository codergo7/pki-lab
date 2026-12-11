<script setup lang="ts">
// cert-manager + trust-manager. The slide needs `clicks: 7`.
//  1 Certificate  2 CertificateRequest  3 ClusterIssuer: the Secret IS the CA  4 the issued Secret (ca.crt = ROOT)
//  5 renewal loop  6 Ready=True is not "valid"  7 trust-manager Bundle -> labelled namespaces
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const nss = [
  { n: 'app', l: true }, { n: 'legacy', l: true }, { n: 'istio-system', l: true }, { n: 'pki-demo', l: false }, { n: 'kube-system', l: false },
]
</script>

<template>
  <div class="cm">
    <div class="pipe">
      <div class="box" :class="{ on: s >= 1 }">
        <div class="k">Certificate</div>
        <pre class="y">dnsNames: [gw.pki.lab]
usages: [server auth]
privateKey: ECDSA 256
duration: 24h
renewBefore: 8h</pre>
      </div>
      <div class="ar" :class="{ on: s >= 2 }" />
      <div class="box" :class="{ on: s >= 2 }">
        <div class="k">CertificateRequest</div>
        <div class="sm">a CSR, made by cert-manager<br>new key each time</div>
      </div>
      <div class="ar" :class="{ on: s >= 3 }" />
      <div class="box issuer" :class="{ on: s >= 3 }">
        <div class="k">ClusterIssuer internal-ca</div>
        <div class="sm">signs with the key in<br><span class="mono">Secret cert-manager/internal-ca</span></div>
        <div class="warn">⚠ the Secret IS the CA</div>
      </div>
      <div class="ar" :class="{ on: s >= 4 }" />
      <div class="box" :class="{ on: s >= 4 }">
        <div class="k">Secret gw-pki-lab-tls</div>
        <div class="kv"><span>tls.crt</span>leaf + Internal CA</div>
        <div class="kv"><span>tls.key</span>EC P-256</div>
        <div class="kv hl"><span>ca.crt</span><b>Root R1</b> ← phase 6</div>
      </div>
    </div>
    <svg class="loop" :class="{ on: s >= 5 }" viewBox="0 0 900 50" preserveAspectRatio="none">
      <path d="M800,4 C800,46 100,46 100,4" class="lp" />
      <circle r="6" fill="var(--int)"><animateMotion dur="3s" repeatCount="indefinite" path="M800,4 C800,46 100,46 100,4" /></circle>
    </svg>
    <div class="loopl" :class="{ on: s >= 5 }">renewal at notAfter − renewBefore · new key (rotationPolicy Always) · the gateway reloads it via SDS, no restart</div>

    <div class="bottom">
      <div class="trap" :class="{ on: s >= 6 }">
        <div class="k">Certificate for <span class="mono">www.google.com</span></div>
        <div class="two">
          <div><span class="stamp ok">READY=TRUE</span><div class="sm">cert-manager</div></div>
          <div><span class="stamp bad">INVALID</span><div class="sm mono">permitted subtree violation</div></div>
        </div>
        <div class="sm">A CA signs anything. Only verifiers enforce name constraints. Use approver-policy to refuse the request itself.</div>
      </div>
      <div class="bundle" :class="{ on: s >= 7 }">
        <div class="k">trust-manager Bundle <span class="mono">pki-lab-roots</span></div>
        <div class="src">Root R1 <span class="sm">(ConfigMap pki-trust/pki-lab-root)</span></div>
        <div class="fan">
          <div v-for="(n, i) in nss" :key="n.n" class="ns" :class="{ lit: n.l }" :style="{ transitionDelay: `${0.3 + i * 0.15}s` }">
            <span class="mono">{{ n.n }}</span>
            <span class="lab">{{ n.l ? 'pki-lab.io/trust=enabled → root.crt' : 'no label → nothing' }}</span>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cm { margin-top: 0.2rem; }
.pipe { display: grid; grid-template-columns: 1fr 26px 1fr 26px 1.1fr 26px 1.1fr; align-items: stretch; }
.box { background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.5rem 0.6rem; box-shadow: 0 10px 22px -16px rgba(20,33,61,.4);
  opacity: 0; transform: translateY(18px) scale(0.95); transition: all 0.55s cubic-bezier(0.2, 0.8, 0.2, 1.2); }
.box.on { opacity: 1; transform: none; }
.box.issuer { border: 2px solid var(--int); }
.k { font-weight: 800; font-size: 0.74rem; color: var(--navy); margin-bottom: 0.2rem; }
.y { margin: 0; background: none !important; padding: 0 !important; font: 0.58rem/1.45 'JetBrains Mono', monospace; color: var(--int); }
.sm { font-size: 0.6rem; color: var(--muted); line-height: 1.35; }
.warn { margin-top: 0.3rem; font: 700 0.6rem 'JetBrains Mono', monospace; color: var(--red); animation: blinkw 1.4s infinite; }
@keyframes blinkw { 50% { opacity: 0.45; } }
.kv { font: 0.58rem/1.5 'JetBrains Mono', monospace; }
.kv span { display: inline-block; width: 3.2rem; color: var(--faint); }
.kv.hl { background: var(--root-soft); border-radius: 4px; color: var(--root); }
.ar { position: relative; }
.ar::before { content: ''; position: absolute; top: 50%; left: 3px; right: 3px; height: 2px; background: var(--int); transform: scaleX(0); transform-origin: left; transition: transform 0.5s; }
.ar::after { content: ''; position: absolute; top: calc(50% - 4px); right: 0; border: 5px solid transparent; border-left: 7px solid var(--int); opacity: 0; transition: opacity 0.2s 0.4s; }
.ar.on::before { transform: scaleX(1); } .ar.on::after { opacity: 1; }
.loop { width: 100%; height: 2rem; opacity: 0; transition: opacity 0.5s; } .loop.on { opacity: 1; }
.lp { fill: none; stroke: var(--int); stroke-width: 2; stroke-dasharray: 6 6; vector-effect: non-scaling-stroke; animation: flowdash 0.9s linear infinite; }
.loopl { text-align: center; font: 600 0.6rem 'JetBrains Mono', monospace; color: var(--int); opacity: 0; transition: opacity 0.5s 0.2s; } .loopl.on { opacity: 1; }
.bottom { display: grid; grid-template-columns: 1fr 1.25fr; gap: 0.8rem; margin-top: 0.55rem; }
.trap, .bundle { background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.5rem 0.7rem; opacity: 0; transform: translateY(14px); transition: all 0.55s; }
.trap.on, .bundle.on { opacity: 1; transform: none; }
.two { display: flex; gap: 1.2rem; margin: 0.35rem 0; }
.src { font-weight: 700; color: var(--root); font-size: 0.72rem; }
.fan { display: grid; grid-template-columns: 1fr; gap: 0.18rem; margin-top: 0.3rem; }
.ns { display: flex; justify-content: space-between; font-size: 0.6rem; padding: 0.12rem 0.45rem; border-radius: 6px; background: var(--paper); color: var(--faint);
  transition: all 0.4s; }
.bundle.on .ns.lit { background: var(--root-soft); color: var(--root); font-weight: 700; }
.lab { font-size: 0.55rem; }
</style>
