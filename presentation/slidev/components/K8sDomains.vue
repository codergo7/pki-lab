<script setup lang="ts">
// Kubernetes' own PKI: four separate trust domains, then what the cluster CA key really means.
// The slide needs `clicks: 6`.
//  1 cluster CA (ours)  2 etcd CA  3 front-proxy CA  4 service-account key (not a CA)
//  5 the CA key = system:masters   6 no revocation: the deleted CSR's cert still works
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const doms = [
  { n: 'Cluster CA', tag: 'ours: Kubernetes CA, under R1', col: 'var(--k8s)', soft: 'var(--k8s-soft)',
    items: ['apiserver serving cert', 'kubelet client + serving', 'admin kubeconfig', 'CSR API signer'] },
  { n: 'etcd CA', tag: 'kubeadm, self-signed', col: '#4a5568', soft: '#eef0f4',
    items: ['etcd peers + server', 'apiserver → etcd client', 'cluster-CA cert to etcd:', '"alert unknown ca"'] },
  { n: 'front-proxy CA', tag: 'kubeadm, self-signed', col: '#4a5568', soft: '#eef0f4',
    items: ['aggregated APIs', 'X-Remote-User header is', 'trusted only from a', 'front-proxy client cert'] },
  { n: 'Service-account key', tag: 'a key pair, not a CA', col: '#4a5568', soft: '#eef0f4',
    items: ['signs pod tokens (JWT)', 'sa.key / sa.pub', 'no certificate at all', 'checked by the apiserver'] },
]
</script>

<template>
  <div class="kd">
    <div class="doms">
      <div v-for="(d, i) in doms" :key="i" class="dom" :class="{ on: s >= i + 1, hot: s >= 5 && i === 0 }"
           :style="{ '--c': d.col, '--s': d.soft }">
        <div class="dn">{{ d.n }}</div>
        <div class="dt">{{ d.tag }}</div>
        <div v-for="(it, j) in d.items" :key="j" class="it" :style="{ transitionDelay: `${0.2 + j * 0.1}s` }">{{ it }}</div>
      </div>
    </div>
    <div class="attack" :class="{ on: s >= 5 }">
      <div class="step">
        <div class="lbl">openssl, with the Kubernetes CA key</div>
        <div class="mono cmd">sign CN=mallory, O=<b>system:masters</b></div>
      </div>
      <div class="arr">→</div>
      <div class="step">
        <div class="lbl">curl --cert → apiserver</div>
        <div class="mono res r">whoami: <b>system:masters</b><br>list kube-system Secrets: <b>200</b></div>
      </div>
      <div class="arr">vs</div>
      <div class="step">
        <div class="lbl">a Mesh CA cert, same root</div>
        <div class="mono res g"><b>401</b> Unauthorized</div>
      </div>
    </div>
    <div class="norev" :class="{ on: s >= 6 }">
      <span class="stamp bad">NO REVOCATION</span>
      CSR <span class="mono">alice</span> approved, then deleted: her cert still works until it expires. Kubernetes has no CRL and no OCSP.
    </div>
  </div>
</template>

<style scoped>
.kd { margin-top: 0.3rem; }
.doms { display: grid; grid-template-columns: repeat(4, 1fr); gap: 0.7rem; }
.dom { background: var(--s); border: 2px solid transparent; border-radius: 14px; padding: 0.6rem 0.7rem; min-height: 9.2rem;
  opacity: 0; transform: perspective(600px) rotateY(-35deg) translateX(-20px); transition: all 0.7s cubic-bezier(0.2, 0.8, 0.2, 1.1); }
.dom.on { opacity: 1; transform: none; border-color: var(--c); }
.dom.hot { box-shadow: 0 0 0 4px rgba(192, 53, 43, 0.25), 0 0 30px rgba(192, 53, 43, 0.35); border-color: var(--red); animation: pulse 1.6s infinite; }
@keyframes pulse { 50% { box-shadow: 0 0 0 7px rgba(192, 53, 43, 0.12), 0 0 40px rgba(192, 53, 43, 0.45); } }
.dn { font-weight: 800; font-size: 0.9rem; color: var(--c); }
.dt { font: 0.58rem 'JetBrains Mono', monospace; color: var(--faint); margin-bottom: 0.35rem; }
.it { font-size: 0.66rem; color: var(--ink); line-height: 1.45; opacity: 0; transition: opacity 0.4s; }
.dom.on .it { opacity: 1; }
.attack { display: flex; align-items: center; gap: 0.7rem; margin-top: 0.9rem; padding: 0.6rem 0.8rem; border-radius: 12px; background: #fff; border: 1px solid var(--card-line);
  opacity: 0; transform: translateY(14px); transition: all 0.6s cubic-bezier(0.2, 0.8, 0.2, 1.1); }
.attack.on { opacity: 1; transform: none; }
.step { flex: 1; }
.lbl { font-size: 0.6rem; color: var(--faint); margin-bottom: 0.15rem; }
.cmd { font-size: 0.68rem; color: var(--navy); }
.res { font-size: 0.66rem; }
.res.r { color: var(--red); } .res.g { color: var(--green); }
.arr { font-weight: 800; color: var(--faint); }
.norev { margin-top: 0.6rem; font-size: 0.74rem; color: var(--ink); opacity: 0; transform: translateX(-12px); transition: all 0.5s; display: flex; gap: 0.7rem; align-items: center; }
.norev.on { opacity: 1; transform: none; }
</style>
