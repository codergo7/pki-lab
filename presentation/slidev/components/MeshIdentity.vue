<script setup lang="ts">
// Mesh identity: the SPIFFE cert, how it is issued, and where the CA key lives. The slide needs `clicks: 6`.
//  1 the cert and its URI SAN   2 CSR + ServiceAccount token   3 phase 5A: istiod holds the key (24 h)
//  4 phase 5B: the key moves to cert-manager (1 h)   5 migration with traffic: 0 failed   6 istiod can still READ it
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
</script>

<template>
  <div class="mi">
    <div class="left">
      <div class="crt" :class="{ on: s >= 1 }">
        <div class="hd">workload cert of app/web</div>
        <div class="f"><span>subject</span><i>(empty)</i></div>
        <div class="f"><span>SAN</span>
          <b class="uri"><u class="p1">spiffe://pki.lab</u><u class="p2">/ns/app</u><u class="p3">/sa/web</u></b>
        </div>
        <div class="legend">
          <span class="l1">trust domain</span><span class="l2">namespace</span><span class="l3">ServiceAccount</span>
        </div>
        <div class="f"><span>EKU</span>serverAuth + clientAuth</div>
        <div class="f"><span>issuer</span><b class="ca-mesh">PKI Lab Mesh CA G1</b></div>
        <div class="f"><span>key</span>RSA 2048 (sidecar default)</div>
      </div>
      <div class="csr" :class="{ on: s >= 2 }">
        <div class="flow-row">
          <div class="pill">istio-agent</div>
          <div class="wire"><span class="pk" /> CSR + ServiceAccount token</div>
          <div class="pill mesh">CA</div>
        </div>
        <div class="sm">The CA asks the apiserver whether the token is real (TokenReview), then signs exactly that identity.
          The pod name and IP do not matter.</div>
      </div>
    </div>
    <div class="right">
      <div class="where">
        <div class="col a" :class="{ on: s >= 3, dim: s >= 4 }">
          <div class="ph">5A · plug-in CA</div>
          <div class="who">istiod</div>
          <div class="slot"><span class="key" :class="{ here: s >= 3 && s < 4 }">🔑</span></div>
          <div class="sm mono">Secret istio-system/cacerts</div>
          <div class="life"><span style="width: 100%" />24 h</div>
        </div>
        <div class="col b" :class="{ on: s >= 4 }">
          <div class="ph">5B · istio-csr</div>
          <div class="who">cert-manager</div>
          <div class="slot"><span class="key" :class="{ here: s >= 4 }">🔑</span></div>
          <div class="sm mono">Secret cert-manager/mesh-ca</div>
          <div class="life"><span style="width: 4.2%" />1 h</div>
        </div>
        <div class="fly" :class="{ go: s >= 4 }">🔑</div>
      </div>
      <div class="mig" :class="{ on: s >= 5 }">
        <div class="big">0 <small>failed</small></div>
        <div class="sm">83 requests during the switch (istiod upgrade, delete cacerts, restart gateway, restart web).
          <b>The root did not change</b>, so old and new certs trust each other.</div>
      </div>
      <div class="eye" :class="{ on: s >= 6 }">
        <span class="stamp warn">FINDING</span>
        istiod's ClusterRole reads <b>every Secret in the cluster</b>. It no longer uses the key, but it can still read it.
        Keep CA keys out of Secrets: step-issuer, Vault, KMS.
      </div>
    </div>
  </div>
</template>

<style scoped>
.mi { display: grid; grid-template-columns: 1.05fr 1fr; gap: 1.1rem; margin-top: 0.3rem; }
.crt { background: #fff; border-radius: 12px; border-left: 5px solid var(--mesh); padding: 0.6rem 0.8rem; box-shadow: 0 12px 26px -18px rgba(20,33,61,.5);
  opacity: 0; transform: rotateX(30deg) translateY(16px); transition: all 0.7s cubic-bezier(0.2, 0.8, 0.2, 1.1); }
.crt.on { opacity: 1; transform: none; }
.hd { font: 700 0.7rem 'JetBrains Mono', monospace; color: var(--mesh); margin-bottom: 0.25rem; }
.f { font: 0.64rem/1.6 'JetBrains Mono', monospace; }
.f span { display: inline-block; width: 3.6rem; color: var(--faint); }
.uri { font-size: 0.74rem; display: inline-flex; }
.uri u { margin: 0; text-decoration: none; padding-bottom: 2px; background-repeat: no-repeat; background-size: 0% 3px; background-position: 0 100%; transition: background-size 0.6s; }
.crt.on .uri u { background-size: 100% 3px; }
.p1 { background-image: linear-gradient(var(--root), var(--root)); transition-delay: 0.5s !important; }
.p2 { background-image: linear-gradient(var(--k8s), var(--k8s)); transition-delay: 0.9s !important; }
.p3 { background-image: linear-gradient(var(--mesh), var(--mesh)); transition-delay: 1.3s !important; }
.legend { display: flex; gap: 0.8rem; margin: 0 0 0.2rem 3.6rem; font: 600 0.52rem 'JetBrains Mono', monospace; }
.l1 { color: var(--root); } .l2 { color: var(--k8s); } .l3 { color: var(--mesh); }
.csr { margin-top: 0.6rem; background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.5rem 0.7rem; opacity: 0; transform: translateY(12px); transition: all 0.5s; }
.csr.on { opacity: 1; transform: none; }
.flow-row { display: flex; align-items: center; gap: 0.5rem; margin-bottom: 0.3rem; }
.pill { font: 700 0.6rem 'JetBrains Mono', monospace; padding: 0.2rem 0.5rem; border-radius: 99px; background: var(--paper); color: var(--navy); }
.pill.mesh { background: var(--mesh-soft); color: var(--mesh); }
.wire { flex: 1; position: relative; font: 600 0.55rem 'JetBrains Mono', monospace; color: var(--faint); text-align: center; border-bottom: 2px dashed var(--mesh); padding-bottom: 2px; }
.pk { position: absolute; bottom: -6px; left: 0; width: 10px; height: 10px; border-radius: 99px; background: var(--mesh); box-shadow: 0 0 10px var(--mesh); }
.csr.on .pk { animation: run 1.8s ease-in-out infinite; }
@keyframes run { from { left: 0; } to { left: calc(100% - 10px); } }
.sm { font-size: 0.6rem; color: var(--muted); line-height: 1.4; }
.where { position: relative; display: grid; grid-template-columns: 1fr 1fr; gap: 0.6rem; }
.col { background: #fff; border: 1px solid var(--card-line); border-radius: 12px; padding: 0.5rem 0.6rem; text-align: center; opacity: 0; transform: translateY(12px); transition: all 0.5s; }
.col.on { opacity: 1; transform: none; } .col.dim { opacity: 0.55; }
.ph { font: 700 0.58rem 'JetBrains Mono', monospace; color: var(--faint); letter-spacing: 0.05em; }
.who { font-weight: 800; color: var(--navy); font-size: 0.85rem; }
.slot { height: 2.2rem; display: grid; place-items: center; }
.key { font-size: 1.5rem; opacity: 0; transition: opacity 0.3s; } .key.here { opacity: 1; }
.col.b .key.here { transition-delay: 1s; }
.fly { position: absolute; top: 2.6rem; left: 22%; font-size: 1.5rem; opacity: 0; pointer-events: none; }
.fly.go { animation: fly 1.1s cubic-bezier(0.5, 0, 0.3, 1) forwards; }
@keyframes fly { 0% { left: 22%; opacity: 1; transform: rotate(0); } 50% { top: 0.8rem; transform: rotate(200deg) scale(1.3); } 95% { opacity: 1; } 100% { left: 72%; top: 2.6rem; opacity: 0; transform: rotate(360deg); } }
.life { position: relative; margin-top: 0.3rem; height: 14px; border-radius: 4px; background: var(--mesh-soft); font: 700 0.52rem/14px 'JetBrains Mono', monospace; color: var(--navy); }
.life span { position: absolute; left: 0; top: 0; bottom: 0; background: var(--mesh); opacity: 0.35; border-radius: 4px; }
.mig { display: flex; gap: 0.8rem; align-items: center; margin-top: 0.6rem; background: var(--green-soft); border-radius: 12px; padding: 0.45rem 0.7rem; opacity: 0; transform: scale(0.92); transition: all 0.5s cubic-bezier(0.2, 0.8, 0.2, 1.4); }
.mig.on { opacity: 1; transform: none; }
.big { font-size: 2rem; font-weight: 800; color: var(--green); line-height: 1; } .big small { font-size: 0.7rem; }
.eye { margin-top: 0.55rem; font-size: 0.64rem; color: var(--ink); background: var(--orange-soft); border-radius: 12px; padding: 0.45rem 0.7rem; opacity: 0; transform: translateX(14px); transition: all 0.5s; line-height: 1.45; }
.eye.on { opacity: 1; transform: none; }
.eye .stamp { margin-right: 0.4rem; }
</style>
