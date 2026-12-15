<script setup lang="ts">
// ACME at the edge as a port map: who opens which connection, to which port. The slide needs `clicks: 5`.
//  1 ACME API: lego → step-ca :9000 (HTTPS)   2 step-ca looks up app.pki.lab in pki-dns
//  3 the challenge: step-ca → app.pki.lab TCP 80 (fixed: RFC 8555 §8.3)   4 inside the VM: HAProxy :80 → lego 127.0.0.1:8888
//  5 what if: port 80 blocked, or the CA tried :8888 directly
// Sources: vm/haproxy.cfg, vm/provision.sh (LEGO_HTTP_ADDRESS), step-ca/ca.json.tpl ("address": ":9000"), scripts/edge.sh.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => $clicks.value)
const say = [
  ['Two machines, and four connections', 'The CA runs in Docker on the laptop. HAProxy and lego run on the load-balancer VM.'],
  ['① lego talks to the ACME API', 'Outgoing HTTPS from the VM to step-ca on :9000. This port is our choice ("address" in ca.json). Let\'s Encrypt uses 443.'],
  ['② step-ca looks up the name', 'It asks DNS where app.pki.lab is. It checks the NAME, so it must reach the address that the name points to.'],
  ['③ step-ca connects to app.pki.lab on TCP port 80', 'Plain HTTP, no TLS, and always port 80: RFC 8555 says the request "MUST be sent to TCP port 80". No setting can change it.'],
  ['④ HAProxy hands the challenge to lego', 'Only the path /.well-known/acme-challenge/ goes to lego on 127.0.0.1:8888. Everything else gets a 301 to https.'],
  ['⑤ What can go wrong', 'Port 80 blocked by a firewall or NAT: the challenge fails, no certificate. And 8888 listens on loopback only: nobody outside the VM can reach it.'],
][Math.min(s.value, 5)]
</script>

<template>
  <div class="ap">
    <div class="map">
      <svg viewBox="0 0 896 290" class="wires">
        <defs>
          <marker v-for="m in [['ap-o', '#c2570c'], ['ap-b', '#2459c9'], ['ap-g', '#1f8a5b'], ['ap-r', '#c0352b'], ['ap-n', '#4a5568']]" :id="m[0]" :key="m[0]"
            viewBox="0 0 10 10" refX="9" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" :fill="m[1]" /></marker>
        </defs>
        <g class="w" :class="{ on: s >= 1 }" stroke="#2459c9"><path d="M560,252 C430,252 420,128 318,118" class="flow" marker-end="url(#ap-b)" /></g>
        <g class="w" :class="{ on: s >= 2 }" stroke="#4a5568"><path d="M150,140 L150,190" class="flow" marker-end="url(#ap-n)" /></g>
        <g class="w" :class="{ on: s >= 3 }" stroke="#c2570c"><path d="M318,72 L572,72" class="flow" marker-end="url(#ap-o)" /></g>
        <g class="w" :class="{ on: s >= 4 }" stroke="#1f8a5b"><path d="M600,150 L600,202" class="flow" marker-end="url(#ap-g)" /></g>
        <g class="w" :class="{ on: s >= 5 }" stroke="#c0352b"><path d="M318,100 C420,110 470,200 552,222" class="flow" marker-end="url(#ap-r)" /></g>
      </svg>

      <div class="zone" style="left: 0; top: 0; width: 330px; height: 290px"><span>💻 laptop · Docker</span></div>
      <div class="zone vm" style="left: 530px; top: 0; width: 366px; height: 290px"><span>🖥 VM pki-lb · multipass</span></div>

      <div class="box ca" style="left: 14px; top: 34px; width: 304px">
        <b>🏛 step-ca · Edge CA G1</b>
        <div class="ports"><span class="port in">listens :9000 · HTTPS (ACME API)</span></div>
        <small>published on the host bridge 10.97.0.1:9000</small>
      </div>
      <div class="box dns" style="left: 14px; top: 196px; width: 304px">
        <b>📖 pki-dns</b><small>app.pki.lab → the VM's IP</small>
      </div>

      <div class="box hap" style="left: 572px; top: 34px; width: 310px">
        <b>HAProxy</b>
        <div class="ports">
          <span class="port in" :class="{ hot: s === 3 || s === 4, bad: s === 5 }">:80 HTTP</span><span class="port in">:443 TLS</span><span class="port in">:8443 ext</span>
        </div>
        <small>:80 has one job besides the 301 → https: the challenge path</small>
      </div>
      <div class="box lego" style="left: 552px; top: 202px; width: 330px">
        <b>lego · ACME client</b>
        <div class="ports"><span class="port lo" :class="{ hot: s === 4 }">127.0.0.1:8888 · loopback only</span></div>
        <small>default would be ":80"; we moved it (LEGO_HTTP_ADDRESS)</small>
      </div>

      <div class="lbl b" style="left: 360px; top: 214px" :class="{ on: s >= 1 }">① ACME API<br><span class="mono">HTTPS → :9000</span><br><small>new-order · challenge · finalize</small></div>
      <div class="lbl n" style="left: 160px; top: 152px" :class="{ on: s >= 2 }">② where is app.pki.lab?</div>
      <div class="lbl o" style="left: 330px; top: 18px" :class="{ on: s >= 3 }">③ GET /.well-known/acme-challenge/&lt;token&gt;<br><span class="mono">TCP 80 · plain HTTP · fixed</span></div>
      <div class="lbl g" style="left: 610px; top: 160px" :class="{ on: s >= 4 }">④ that path → 127.0.0.1:8888</div>
      <div class="lbl r" style="left: 372px; top: 128px" :class="{ on: s >= 5 }">✗ straight to :8888?<br><small>the CA never tries it, and loopback refuses it</small></div>
      <Transition name="pop"><div v-if="s >= 5" class="wall" style="left: 512px; top: 52px">🧱</div></Transition>
    </div>

    <div class="say" :class="{ bad: s >= 5 }">
      <Transition name="pop" mode="out-in"><div :key="s"><b>{{ say[0] }}</b><p>{{ say[1] }}</p></div></Transition>
    </div>
  </div>
</template>

<style scoped>
.ap { display: flex; flex-direction: column; gap: 0.6rem; }
.map { position: relative; width: 896px; height: 290px; }
.wires { position: absolute; inset: 0; width: 896px; height: 290px; overflow: visible; z-index: 1; pointer-events: none; }
.w { opacity: 0; transition: opacity 0.5s; fill: none; stroke-width: 3; }
.w.on { opacity: 1; }
.zone { position: absolute; border: 2px dashed var(--line); border-radius: 16px; }
.zone span { position: absolute; top: -0.7rem; left: 0.8rem; background: var(--paper); padding: 0 0.4rem; font: 700 0.6rem 'JetBrains Mono', monospace; color: var(--faint); text-transform: uppercase; letter-spacing: 0.08em; }
.zone.vm { border-color: #cdd7ec; }
.box { position: absolute; background: #fff; border: 2px solid var(--navy); border-radius: 12px; padding: 0.4rem 0.6rem; display: flex; flex-direction: column; gap: 0.25rem; z-index: 2; }
.box b { font-size: 0.8rem; color: var(--navy); }
.box small { font-size: 0.58rem; color: var(--muted); }
.box.ca { border-color: var(--edge); background: var(--edge-soft); }
.box.dns { flex-direction: row; align-items: center; gap: 0.6rem; }
.box.lego { border-color: var(--green); }
.ports { display: flex; gap: 0.3rem; flex-wrap: wrap; }
.port { font: 700 0.6rem 'JetBrains Mono', monospace; border-radius: 6px; padding: 0.1rem 0.4rem; border: 1.5px solid var(--blue); color: var(--blue); background: #fff; transition: all 0.4s; }
.port.lo { border-color: var(--green); color: var(--green); border-style: dashed; }
.port.hot { background: #ffd479; border-color: var(--orange); color: var(--navy); transform: scale(1.12); box-shadow: 0 0 0 4px rgba(242, 166, 90, 0.35); }
.port.bad { background: var(--red); border-color: var(--red); color: #fff; }
.lbl { position: absolute; z-index: 3; font-size: 0.62rem; font-weight: 700; line-height: 1.3; background: var(--paper); border-radius: 6px; padding: 0.1rem 0.3rem; opacity: 0; transition: opacity 0.5s 0.3s; }
.lbl.on { opacity: 1; }
.lbl small { font-weight: 500; color: var(--muted); }
.lbl .mono { font-size: 0.6rem; }
.lbl.b { color: var(--blue); } .lbl.n { color: var(--muted); } .lbl.o { color: var(--orange); } .lbl.g { color: var(--green); } .lbl.r { color: var(--red); }
.wall { position: absolute; z-index: 3; font-size: 1.4rem; }
.say { background: var(--navy); color: #e8ecf5; border-radius: 12px; padding: 0.6rem 1rem; min-height: 4.4rem; display: flex; align-items: center; transition: background 0.4s; }
.say.bad { background: #7d221b; }
.say b { color: #ffd479; font-size: 0.96rem; } .say p { margin: 0.15rem 0 0; font-size: 0.8rem; line-height: 1.45; }
</style>
