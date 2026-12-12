<script setup lang="ts">
// Beginner: how a server gets a certificate, and why the client believes it. The slide needs `clicks: 6`.
//  1 the server makes a key pair   2 CSR to the CA   3 the CA checks the name   4 the signed certificate comes back
//  5 a client connects: chain → root in its trust store → ✓   6 an attacker's self-signed "app.pki.lab" → ✗
// Error text is real: curl 8.18 / OpenSSL 3.5 against a self-signed cert.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
</script>

<template>
  <div class="pf">
    <svg viewBox="0 0 896 318" class="wires">
      <defs>
        <marker v-for="m in [['pf-root', '#a8780a'], ['pf-green', '#1f8a5b'], ['pf-red', '#c0352b']]" :id="m[0]" :key="m[0]" viewBox="0 0 10 10" refX="9" refY="5"
          markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" :fill="m[1]" /></marker>
      </defs>
      <g class="w csr" :class="{ on: s >= 2 }"><path d="M215,128 C270,70 300,52 352,52" class="flow" marker-end="url(#pf-root)" /></g>
      <g class="w crt" :class="{ on: s >= 4 }"><path d="M352,86 C300,92 270,140 215,162" class="flow" marker-end="url(#pf-a)" /></g>
      <g class="w tls" :class="{ on: s >= 5 }"><path d="M215,196 L672,196" class="flow" marker-end="url(#pf-green)" /></g>
      <g class="w evil" :class="{ on: s >= 6 }"><path d="M545,272 C610,272 640,250 672,232" class="flow" marker-end="url(#pf-a)" /></g>
    </svg>

    <!-- labels on the wires -->
    <div class="lbl" style="left: 222px; top: 52px" :class="{ on: s >= 2 }">② CSR: "I am app.pki.lab,<br>here is my public key"</div>
    <div class="lbl" style="left: 238px; top: 150px" :class="{ on: s >= 4 }">④ certificate,<br>signed by the CA</div>
    <div class="lbl wide" style="left: 400px; top: 174px" :class="{ on: s >= 5 }">⑤ TLS: "here is my certificate (+ intermediate)"</div>

    <!-- server -->
    <div class="node srv" style="left: 0; top: 110px">
      <div class="h">🖥 server <span class="mono">app.pki.lab</span></div>
      <Transition name="pop"><div v-if="s >= 1" class="row"><span class="k priv">🔑 private</span><span class="k pub">🔓 public</span></div></Transition>
      <Transition name="pop"><div v-if="s >= 4" class="row"><span class="k cert">📄 certificate</span></div></Transition>
      <div class="sub">① the private key is made here and stays here</div>
    </div>

    <!-- CA -->
    <div class="node ca" style="left: 352px; top: 8px">
      <div class="h">🏛 Certificate Authority</div>
      <Transition name="pop"><div v-if="s >= 3" class="check">③ "Do you really control app.pki.lab?"<br><small>ACME challenge, or a human check</small></div></Transition>
      <div v-if="s < 3" class="sub">signs with its own private key</div>
    </div>

    <!-- client -->
    <div class="node cli" style="left: 672px; top: 110px">
      <div class="h">💻 client</div>
      <div class="store"><small>trust store</small>🏛 Root R1<br><small>put there by the admin, the OS, or trust-manager</small></div>
      <Transition name="pop"><div v-if="s >= 5" class="ok">✓ chain ends at a root I trust<br>✓ name matches ✓ dates OK</div></Transition>
    </div>

    <!-- attacker -->
    <div class="node evilbox" :class="{ on: s >= 6 }" style="left: 352px; top: 240px">
      <div class="h">😈 attacker</div>
      <div class="sub">own key, own cert <span class="k bad">"app.pki.lab"</span>, signed by themself</div>
    </div>
    <Transition name="pop">
      <div v-if="s >= 6" class="err" style="left: 640px; top: 276px">
        ✗ <span class="mono">curl: (60) … self-signed certificate (18)</span>
      </div>
    </Transition>
  </div>
  <p class="remember !mt-1" :style="{ opacity: s >= 6 ? 1 : 0, transition: 'opacity .5s .6s' }">
    <b>PKI</b> = key pairs + certificates + CAs + trust stores + the rules: who may issue what, for whom, for how long.
  </p>
</template>

<style scoped>
.pf { position: relative; width: 896px; height: 318px; margin-top: 0.2rem; }
.wires { position: absolute; inset: 0; width: 896px; height: 318px; overflow: visible; }
.w { opacity: 0; transition: opacity 0.5s; fill: none; stroke-width: 3; }
.w.on { opacity: 1; }
.w.csr, .w.crt { color: var(--root); stroke: var(--root); }
.w.tls { color: var(--green); stroke: var(--green); }
.w.evil { color: var(--red); stroke: var(--red); }
.lbl { position: absolute; font-size: 0.64rem; font-weight: 600; color: var(--root); background: var(--paper); padding: 0 0.25rem; line-height: 1.25; opacity: 0; transition: opacity 0.5s 0.2s; }
.lbl.wide { color: var(--green); }
.lbl.bad { color: var(--red); }
.lbl.on { opacity: 1; }
.node { position: absolute; width: 215px; background: #fff; border: 2px solid var(--navy); border-radius: 12px; padding: 0.4rem 0.55rem; display: flex; flex-direction: column; gap: 0.3rem;
  box-shadow: 0 10px 24px -18px rgba(20, 33, 61, 0.6); }
.node.ca { width: 193px; border-color: var(--root); background: var(--root-soft); }
.node.cli { width: 224px; }
.node.evilbox { width: 193px; border-color: var(--red); border-style: dashed; opacity: 0.2; transition: opacity 0.5s; }
.node.evilbox.on { opacity: 1; }
.h { font-weight: 800; font-size: 0.82rem; color: var(--navy); }
.sub { font-size: 0.62rem; color: var(--muted); }
.row { display: flex; gap: 0.3rem; flex-wrap: wrap; }
.k { font: 700 0.62rem 'JetBrains Mono', monospace; border-radius: 6px; padding: 0.1rem 0.35rem; }
.k.priv { background: var(--red-soft); color: var(--red); }
.k.pub { background: var(--green-soft); color: var(--green); }
.k.bad { background: var(--red-soft); color: var(--red); }
.k.cert { background: var(--root-soft); color: var(--root); border: 1px solid var(--root); }
.check { font-size: 0.66rem; font-weight: 700; color: var(--root); }
.check small { font-weight: 500; color: var(--muted); }
.store { background: var(--root-soft); border: 1px dashed var(--root); border-radius: 8px; padding: 0.25rem 0.4rem; font-weight: 700; font-size: 0.74rem; color: var(--root); }
.store small { display: block; font-weight: 500; font-size: 0.56rem; color: var(--muted); }
.store small:first-child { font: 600 0.54rem 'JetBrains Mono', monospace; text-transform: uppercase; letter-spacing: 0.1em; }
.ok { font-size: 0.66rem; font-weight: 700; color: #fff; background: var(--green); border-radius: 8px; padding: 0.25rem 0.4rem; }
.err { position: absolute; width: 256px; font-size: 0.62rem; font-weight: 700; color: #fff; background: var(--red); border-radius: 8px; padding: 0.3rem 0.45rem; animation: shake 0.5s 0.5s; }
.err .mono { font-size: 0.58rem; }
@keyframes shake { 0%, 100% { transform: none; } 25% { transform: translateX(-5px); } 75% { transform: translateX(5px); } }
</style>
