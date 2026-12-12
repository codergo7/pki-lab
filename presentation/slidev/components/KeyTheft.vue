<script setup lang="ts">
// Which key was stolen? The blast radius grows with every click. The slide needs `clicks: 5`.
import { computed } from 'vue'
import { useSlideContext } from '@slidev/client'

const { $clicks } = useSlideContext()
const s = computed(() => Math.min($clicks.value, 5))
const keys = [
  { ic: '⏱', t: 'Session key', area: 'one connection', can: 'Read and change this one connection.', not: 'Other connections, and the server\'s identity.', fix: 'Nothing to do: it is thrown away when the connection ends.', c: 'var(--mesh)' },
  { ic: '🖥', t: 'Server private key', area: 'one name', can: 'Pretend to be app.pki.lab until the certificate expires.', not: 'Old TLS 1.3 recordings (forward secrecy). Other names.', fix: 'New key, new certificate, revoke the old one.', c: 'var(--blue)' },
  { ic: '🧑‍🔧', t: 'Admin SSH key', area: 'one server, and what is on it', can: 'Log in, and take the server private key too.', not: 'The CA: the thief cannot sign new certificates (if no CA key is on that server).', fix: 'Remove it from authorized_keys. Then replace every key on that server.', c: 'var(--edge)' },
  { ic: '🏢', t: 'Intermediate CA key', area: 'every name this CA may sign', can: 'Create valid certificates for any *.pki.lab name.', not: 'Names outside its name constraints.', fix: 'New intermediate, re-issue all its leaves, stop trusting the old one.', c: 'var(--root)' },
  { ic: '🏛', t: 'Root CA key', area: 'everything', can: 'Create new CAs and any certificate. Every client believes it.', not: 'Nothing.', fix: 'New root in every trust store, everywhere. So the root key stays offline.', c: 'var(--red)' },
]
const cur = computed(() => (s.value ? keys[s.value - 1] : null))
</script>

<template>
  <div class="kt">
    <div class="rings">
      <div v-for="i in [5, 4, 3, 2, 1]" :key="i" class="blast" :class="{ on: s >= i, cur: s === i }"
        :style="{ '--c': keys[i - 1].c, width: `${4 + i * 3.1}rem`, height: `${4 + i * 3.1}rem` }"><span>{{ keys[i - 1].t }}</span></div>
      <div class="thief">🥷</div>
    </div>
    <div class="side">
      <Transition name="pop" mode="out-in">
        <div v-if="cur" :key="s" class="cardx" :style="{ '--c': cur.c }">
          <div class="h"><span>{{ cur.ic }}</span><div><small>stolen</small><b>{{ cur.t }}</b></div><em>{{ cur.area }}</em></div>
          <div class="r no"><i>the thief can</i>{{ cur.can }}</div>
          <div class="r ok"><i>still safe</i>{{ cur.not }}</div>
          <div class="r fx"><i>what you do</i>{{ cur.fix }}</div>
        </div>
        <div v-else key="0" class="cardx idle"><b>Not every stolen key is the same disaster.</b><p>The circle shows how far the damage goes.</p></div>
      </Transition>
    </div>
  </div>
</template>

<style scoped>
.kt { display: grid; grid-template-columns: 22rem 1fr; gap: 1.8rem; align-items: center; height: 23rem; }
.rings { position: relative; height: 22rem; }
.blast { position: absolute; left: 50%; bottom: 0; transform: translateX(-50%) scale(0.3); border-radius: 99rem; border: 3px solid var(--c); background: color-mix(in srgb, var(--c) 9%, #fff); opacity: 0; transition: all 0.7s cubic-bezier(0.2, 0.8, 0.2, 1.1); text-align: center; transform-origin: bottom; }
.blast.on { opacity: 1; transform: translateX(-50%); }
.blast.cur { box-shadow: 0 0 0 6px color-mix(in srgb, var(--c) 22%, transparent); }
.blast span { font-size: 0.68rem; font-weight: 800; color: var(--c); position: relative; top: 0.75rem; }
.thief { position: absolute; left: 50%; bottom: 0.9rem; transform: translateX(-50%); font-size: 2.2rem; }
.cardx { background: #fff; border-radius: 16px; border: 1px solid var(--card-line); border-top: 7px solid var(--c, var(--navy)); padding: 1rem 1.2rem; box-shadow: 0 16px 32px -24px rgba(20, 33, 61, 0.6); }
.idle b { font-size: 1.2rem; color: var(--navy); } .idle p { margin: 0.3rem 0 0; color: var(--muted); }
.h { display: flex; gap: 0.8rem; align-items: center; margin-bottom: 0.8rem; }
.h > span { font-size: 2.2rem; } .h small { display: block; font-size: 0.66rem; color: var(--muted); } .h b { font-size: 1.25rem; color: var(--navy); }
.h em { margin-left: auto; font-style: normal; font-weight: 700; font-size: 0.74rem; color: #fff; background: var(--c); border-radius: 99px; padding: 0.2rem 0.7rem; }
.r { display: grid; grid-template-columns: 6.4rem 1fr; font-size: 0.88rem; line-height: 1.45; padding: 0.5rem 0.6rem; border-radius: 9px; margin-top: 0.4rem; color: var(--ink); }
.r i { font-style: normal; font-weight: 800; font-size: 0.76rem; padding-top: 0.06rem; }
.no { background: var(--red-soft); } .no i { color: var(--red); }
.ok { background: var(--green-soft); } .ok i { color: var(--green); }
.fx { background: var(--blue-soft); } .fx i { color: var(--blue); }
</style>
