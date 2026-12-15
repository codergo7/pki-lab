---
theme: default
title: 'PKI for Kubernetes, Istio and the Edge'
info: |
  One offline root, four intermediates, and every place a certificate is checked:
  kind, step-ca + ACME, cert-manager, Istio (istio-csr), HAProxy. A lab you can rebuild with one command.
colorSchema: light
transition: slide-left
canvasWidth: 980
mdc: true
fonts:
  sans: IBM Plex Sans
  mono: JetBrains Mono
  weights: '400,500,600,700,800'
layout: default
class: navy
---

<div class="h-full flex flex-col justify-center relative">
  <div class="cover-rings">
    <span v-for="i in 5" :key="i" :style="{ animationDelay: `${i * 0.7}s` }" />
  </div>
  <div class="kicker" v-motion :initial="{ opacity: 0, y: -10 }" :enter="{ opacity: 1, y: 0 }">PKI lab · kind · Istio · ACME</div>
  <h1 class="!text-6xl !leading-tight !mb-6">
    <span class="inline-block" v-motion :initial="{ opacity: 0, x: -40 }" :enter="{ opacity: 1, x: 0, transition: { delay: 150 } }">Who do you trust,</span><br>
    <span class="inline-block glow" v-motion :initial="{ opacity: 0, x: -40 }" :enter="{ opacity: 1, x: 0, transition: { delay: 450 } }">and for what?</span>
  </h1>
  <p class="text-2xl max-w-3xl !mb-3" v-motion :initial="{ opacity: 0, y: 10 }" :enter="{ opacity: 1, y: 0, transition: { delay: 750 } }">
    One root, four intermediates, and every place a certificate is checked
  </p>
  <div class="flex gap-2 mt-4" v-motion :initial="{ opacity: 0 }" :enter="{ opacity: 1, transition: { delay: 1050 } }">
    <span class="chip root">Root R1</span><span class="chip edge">Edge</span><span class="chip k8s">Kubernetes</span><span class="chip mesh">Mesh</span><span class="chip int">Internal</span>
  </div>
  <div class="mt-12 text-sm muted" v-motion :initial="{ opacity: 0 }" :enter="{ opacity: 1, transition: { delay: 1300 } }">
    The theory, the lab, and live demos · every number on these slides comes from a real run
  </div>
</div>

<!--
Welcome, everyone. Thank you for coming.

Today is about certificates. Not the theory alone. We look at a real lab.

The question in the title is the whole talk: who do you trust, and for what?

Every TLS connection answers that question. Usually nobody looks at the answer, until a certificate expires and production stops.

I built one small PKI, one root and four intermediates. Then I connected it to Kubernetes, to Istio, and to a load balancer that gets its certificates with ACME.

Everything you see today runs on my laptop. Every number on these slides comes from a real run of the lab.
-->

---
routeAlias: index
title: Index
section: 'Start'
---

<SlideIndex />

<!--
(Presenter: this is the map of the whole deck. Click any title to jump there. Type in the box to filter by any word on a slide or in its notes.
On every slide, Ctrl+K or "/" opens the same search, and the alias "index" brings you back here.)

Here is everything we will see today, in five parts. You do not need to remember it. If you want to go back to something later, this page and the search will find it.
-->

---
clicks: 4
---

<div class="kicker">Why this matters</div>

# One expired certificate is an outage

<div class="grid grid-cols-4 gap-4 mt-8">
  <div v-click="1" class="card story !p-4">
    <div class="big">⌛</div>
    <h3>It expires</h3>
    <p>A cert nobody owned. No alert. Friday night.</p>
  </div>
  <div v-click="2" class="card story !p-4">
    <div class="big">💥</div>
    <h3>Everything stops</h3>
    <p>TLS has no "warning" mode. The handshake fails, every call fails.</p>
  </div>
  <div v-click="3" class="card story !p-4">
    <div class="big">🔍</div>
    <h3>Nobody knows why</h3>
    <p><span class="mono text-xs">unknown ca</span>, <span class="mono text-xs">bad certificate</span>, <span class="mono text-xs">Broken pipe</span>… Which CA? Which side?</p>
  </div>
  <div v-click="4" class="card story !p-4 hl">
    <div class="big">🛠</div>
    <h3>The fix</h3>
    <p>Know your CAs. Automate renewal. Trust as little as possible. Practise the failures.</p>
  </div>
</div>

<p v-click="4" class="remember mt-8">This talk: build the whole chain once, <b>break it on purpose</b>, and read the errors.</p>

<!--
Let me start with a story that many of you know.

[click] A certificate expires. Nobody owned it. There was no alert.

[click] TLS has no warning mode. When the certificate is invalid, the handshake fails. Every request fails.

[click] And the error messages are short and confusing. Unknown CA. Bad certificate. Sometimes only "broken pipe". Which CA? Which side of the connection?

[click] The fix is not magic. Know your CAs. Automate renewal. Trust as little as you can. And practise the failures before they happen.

That is the plan for today. We build the whole chain once, we break it on purpose, and we read the errors together.
-->

---

<div class="kicker">Agenda</div>

# The lab, layer by layer

<div class="grid grid-cols-5 gap-3 mt-6">
  <div v-click class="card !p-4 agenda" style="--c: var(--navy)">
    <div class="n">0</div><h3>Basics</h3>
    <p>Keys and certificates<br>CAs and TLS<br>What goes wrong<br>Renew, revoke, rotate</p>
  </div>
  <div v-click class="card !p-4 agenda" style="--c: var(--root)">
    <div class="n">1</div><h3>Foundations</h3>
    <p>The trust map<br>How a chain is checked<br>The ceremony: one root, four CAs</p>
  </div>
  <div v-click class="card !p-4 agenda" style="--c: var(--k8s)">
    <div class="n">2</div><h3>Platform</h3>
    <p>Kubernetes' own PKI<br>The edge: step-ca + ACME<br>cert-manager + trust-manager</p>
  </div>
  <div v-click class="card !p-4 agenda" style="--c: var(--mesh)">
    <div class="n">3</div><h3>Mesh &amp; flows</h3>
    <p>SPIFFE identities<br>STRICT mTLS<br>Crossing boundaries</p>
  </div>
  <div v-click class="card !p-4 agenda" style="--c: var(--red)">
    <div class="n">4</div><h3>Operations</h3>
    <p>Renew, revoke, rotate<br>The failure gallery<br>Takeaways</p>
  </div>
</div>

<div v-click class="flex items-center gap-3 mt-8">
  <span class="demo-badge"><span class="dot" />LIVE</span>
  <span class="text-sm muted">Every live demo has a replay slide right after it, so nothing depends on the Wi-Fi.</span>
</div>

<!--
Here is the plan.

[click] We start from zero: keys, certificates, certificate authorities, TLS, and what can go wrong. Ten minutes, with pictures.

[click] Then the foundations of the lab: a map of the lab, how a client checks a chain, and the ceremony that creates our CAs.

[click] Then the platform: Kubernetes and its own PKI, the edge with ACME, and cert-manager.

[click] Then the mesh: workload identities, strict mutual TLS, and what happens when traffic crosses a boundary.

[click] And at the end, operations: renewal, revocation, rotation, and a gallery of failures.

[click] Each live demo has a replay slide right after it. If the demo breaks, we still see the real output.
-->

---
layout: default
class: navy
routeAlias: basics
section: '0 · Basics'
---

<div class="h-full flex flex-col justify-center relative">
  <div class="cover-rings">
    <span v-for="i in 4" :key="i" :style="{ animationDelay: `${i * 0.8}s` }" />
  </div>
  <div class="kicker" v-motion :initial="{ opacity: 0, y: -10 }" :enter="{ opacity: 1, y: 0 }">Part 0 · for everyone</div>
  <h1 class="!text-5xl !leading-tight !mb-5">
    <span class="inline-block" v-motion :initial="{ opacity: 0, x: -40 }" :enter="{ opacity: 1, x: 0, transition: { delay: 150 } }">PKI from zero</span><br>
    <span class="inline-block glow !text-3xl" v-motion :initial="{ opacity: 0, x: -40 }" :enter="{ opacity: 1, x: 0, transition: { delay: 450 } }">in six pictures</span>
  </h1>
  <div class="basics-steps">
    <span v-for="(t, i) in ['🔑 key pairs', '📄 certificates', '🏛 CAs and trust', '🤝 the TLS handshake', '🚦 what can go wrong', '🔁 renew, revoke, rotate']" :key="t"
      v-motion :initial="{ opacity: 0, y: 14 }" :enter="{ opacity: 1, y: 0, transition: { delay: 700 + i * 140 } }">{{ t }}</span>
  </div>
  <div class="mt-10 text-sm muted" v-motion :initial="{ opacity: 0 }" :enter="{ opacity: 1, transition: { delay: 1700 } }">
    Already know this? Skip to <span class="mono">/foundations</span>. Everything after builds on these six ideas.
  </div>
</div>

<!--
Before the lab, ten minutes of basics. If you work with certificates every day, relax for a moment. If not, these six pictures are all you need to follow the rest.

Key pairs. Certificates. Certificate authorities and trust. The TLS handshake. What can go wrong. And the life of a certificate: renew, revoke, rotate.

(Presenter: to skip this part, go to the slide alias "foundations".)
-->

---
clicks: 6
routeAlias: b0-keys
---

<div class="kicker">Basics 1 · Public and private keys</div>

# One key locks, the other one opens

<KeyPair />

<!--
Everything in PKI starts with a key pair.

[click] Bob creates two keys at the same time. They are linked by mathematics. The private key stays with Bob. Always. The public key, as the name says, is for everybody.

[click] So Bob sends his public key to Alice. Eve listens on the network, and she gets it too. That is fine. A public key is not a secret.

[click] Scenario one: encryption. Alice writes a message and locks it with Bob's public key. On the wire it is noise. Eve sees noise.

[click] Only Bob's private key opens it. Not Alice, not Eve. Only Bob.

[click] Scenario two: signatures. Now it goes the other way. Bob signs a message with his private key. Alice checks the signature with Bob's public key. If it matches, she knows two things: Bob wrote it, and nobody changed it.

[click] Eve changes ten euros to one thousand euros. The signature no longer matches. Alice sees it immediately.

Remember the two rules at the bottom. And the most important one: you cannot compute the private key from the public key. So if you lose the private key, you lose the identity. That is why this whole talk keeps asking: where is the key?

In TLS, the private key is mainly used for signatures. The data itself is encrypted with a fast shared key. We see that in two slides.
-->

---
clicks: 6
routeAlias: b0-cert
---

<div class="kicker">Basics 2 · What is a certificate?</div>

# A certificate is a signed ID card for a public key

<CertAnatomy />

<!--
A public key alone is just a number. Whose number is it? A certificate answers that question.

Think of a passport. The values on the right come from the real certificate of our edge, app dot pki dot lab, a few minutes ago.

[click] The name. In a certificate, the name lives in the SAN, the Subject Alternative Name. Our certificate's subject is even empty. Clients look at the SAN.

[click] The public key. That is the photo in the passport. Only the person with the matching private key "fits the photo".

[click] The validity dates. Before or after them, the certificate is worth nothing. Our edge certificates live only minutes.

[click] The issuer: who vouches for this name. Here, our Edge CA.

[click] Extensions: what the certificate may be used for. A server, a client, or a CA. A passport is valid for travel; this one is valid for a TLS server.

[click] And the stamp: the issuer signed all of this with its private key. Change one byte, and the signature breaks.

Two things to remember. A certificate is public: you can show it to everyone. And the private key is not inside it.
-->

---
clicks: 6
routeAlias: b0-pki
---

<div class="kicker">Basics 3 · What is a PKI?</div>

# The CA vouches; the client decides whom to believe

<PkiFlow />

<!--
How does a server get a certificate, and why does a client believe it?

[click] It starts on the server. The server creates its key pair. The private key is created there, and it stays there.

[click] The server sends a certificate signing request, a CSR, to a certificate authority. It says: "I am app dot pki dot lab, and here is my public key." Note: the private key is not in it.

[click] The CA checks the claim. Do you really control this name? On the internet that is an automatic ACME challenge. In a company it can be a human check, or a Kubernetes rule.

[click] If the check passes, the CA signs the certificate and sends it back.

[click] Now a client connects. The server shows its certificate. The client follows the signatures up to a root. Is that root in my trust store? The trust store is a list of roots the client believes. The admin, the operating system, or in our lab trust-manager, puts them there. Yes? Then check the name and the dates. Connected.

[click] Now an attacker. Anybody can create a certificate that says "app dot pki dot lab". It is free. But they sign it themselves. The client looks for that issuer in its trust store, and does not find it. This is the real error from curl: self-signed certificate.

So a PKI is not one product. It is key pairs, certificates, CAs, trust stores, and the rules: who may issue what, for whom, and for how long.
-->

---
clicks: 7
routeAlias: b0-tls
---

<div class="kicker">Basics 4 · How TLS works</div>

# The TLS 1.3 handshake, one message at a time

<TlsHandshake />

<!--
Where do certificates meet the network? In the TLS handshake. This is TLS 1.3, what you get today.

[click] The client says hello. Which TLS versions and ciphers it supports. Which name it wants: that is SNI, so one server can host many names. And it sends half of a key exchange.

[click] The server answers with the other half. Now both sides compute the same secret key. Eve saw both halves, and she still cannot compute it. That is the magic of Diffie-Hellman. From this point, everything is encrypted.

[click] The server sends its certificate, and the intermediate CA. Not the root: the client must already have the root.

[click] Now an important detail. A certificate is public. Anybody can copy it. So the server must prove that it holds the private key. It signs the handshake with it. That is CertificateVerify.

[click] The client checks: does the chain end at a root I trust? Is the name in the SAN? Are we inside the dates? Is the usage right? One "no", and the handshake stops with an error.

[click] Both sides send Finished, and the real data flows, protected by the fast shared key.

[click] One more variant. In mutual TLS, the server also asks: and who are you? The client sends its own certificate and signature, and the server checks them the same way. Now both sides know each other. Istio does this on every call between two pods. Keep that in mind for the mesh part.
-->

---
clicks: 6
routeAlias: b0-fail
---

<div class="kicker">Basics 5 · Possible scenarios</div>

# Four checks, six stories

<TlsScenarios />

<!--
Let us run some scenarios through the four checks the client makes. Trusted issuer, right name, valid now, holds the key.

[click] A normal day. Our certificate, from our CA. All four checks pass. Connected.

[click] The impostor. A self-signed certificate with our name. It fails at the first gate: the issuer is not in the trust store.

[click] The wrong name. The certificate is real, from our CA, but for another name. Fails at gate two. This is the real curl message from our lab. Please: never fix this with minus k, insecure.

[click] Somebody forgot to renew. The certificate ended yesterday. Gate three. The outage from the beginning of the talk.

[click] An attacker copies our certificate. That is easy: it is public. But without the private key they cannot sign the handshake. The client ends the handshake. The rule is in the TLS standard: a bad signature means a decrypt error.

[click] And the last story, the dangerous one. The attacker steals the private key. Now all four checks pass. TLS cannot tell the difference. That is why we protect keys, use short lifetimes, and need revocation. Which is the next slide.
-->

---
clicks: 6
routeAlias: b0-life
---

<div class="kicker">Basics 6 · Renewal, revocation, rotation</div>

# Certificates are milk, not wine

<CertLifecycle />

<!--
Certificates do not get better with age. They expire. On purpose.

[click] A certificate is issued. It is valid from notBefore to notAfter.

[click] Time passes. The certificate is in use.

[click] The healthy path: renew early, at about two thirds of the life. Get a new certificate, ideally with a new key. Old and new overlap. The server switches, nobody notices. This overlap is your safety margin: if renewal fails, you still have time to fix it.

[click] The unhealthy path: nobody renews. The end date passes. Every handshake fails. That is the outage from slide two.

[click] Another path: the private key is stolen. We revoke the certificate: the CA publishes "do not trust this one any more", in a CRL or with OCSP. And we make a new key and a new certificate right now. But careful: only clients that check revocation notice. We will see that live later.

[click] The modern answer: short lives and automation. Our edge certificates live ten minutes, our mesh certificates one hour. Renewal happens many times a day, so it is always tested. And a stolen key is useful only for a short time.

Three words you will hear: renew means a new certificate. Rotate the key means a new key pair too. Rotate the CA means a new intermediate. We do that at the end of the talk.
-->

---
layout: default
class: navy
routeAlias: keys
section: '0 · Which key does what?'
---

<div class="h-full flex flex-col justify-center relative">
  <div class="cover-rings">
    <span v-for="i in 4" :key="i" :style="{ animationDelay: `${i * 0.8}s` }" />
  </div>
  <div class="kicker">Part 0 · a closer look</div>
  <h1 class="!text-5xl !leading-tight !mb-5">Which key does what?</h1>
  <div class="basics-steps">
    <span v-for="(t, i) in ['🔁 symmetric and asymmetric', '🤫 agree on a secret', '😈 the attacker in the middle', '📝 the request', '✍ how a CA signs', '🔎 how a client checks', '🗺 all keys in one picture', '🥷 a key is stolen']" :key="t"
      v-motion :initial="{ opacity: 0, y: 14 }" :enter="{ opacity: 1, y: 0, transition: { delay: 300 + i * 130 } }">{{ t }}</span>
  </div>
  <div class="mt-10 text-sm muted">In a hurry? Skip to the cheat sheet: <span class="mono">/b0-words</span></div>
</div>

<!--
You have seen the basics. Now we look inside, one key at a time.

There are only two kinds of keys, and only a few jobs. At the end there is a short quiz.

(Presenter: to skip this part, go to the slide alias "b0-words".)
-->

---
clicks: 5
routeAlias: k-symmetric
---

<div class="kicker">Keys 1 · Symmetric</div>

# One shared key is fast, but how do you share it?

<FlowStage flow="symmetric" />

<!--
[click] Symmetric means one key. Alice and Bob have the same key. It is very fast: six gigabytes per second on one core of this laptop.

[click] Alice locks a message, Bob opens it with the same key. Eve sees only noise.

[click] But how did Bob get the key? Alice had to send it. And Eve is on the same network.

[click] Now Eve opens everything. This is called the key distribution problem.

[click] Asymmetric keys solve it. Bob's public key can travel in the open. But private-key operations are slow: about two thousand per second with RSA. So we combine both: asymmetric to start, symmetric for the data. TLS does exactly this.
-->

---
clicks: 6
routeAlias: k-rsa
---

<div class="kicker">Keys 2 · Agree on a secret, the classic way</div>

# Lock the session key with the server's public key

<FlowStage flow="rsakx" />

<!--
This is the version you see in most courses. TLS 1.2 and older could do it like this.

[click] The server sends its certificate. The server's public key is inside.

[click] The browser invents a random key for this connection. To be exact, it is a value from which both sides compute the session keys.

[click] It locks this key with the server's public key and sends it. Eve records the package.

[click] Only the server's private key opens it. Now both sides have the same key.

[click] And from here, everything is symmetric.

[click] But one year later somebody steals the server's private key. Eve still has the recording. She opens the package, gets the session key, and reads everything. That is why TLS 1.3 removed this method.
-->

---
clicks: 5
routeAlias: k-ecdhe
---

<div class="kicker">Keys 3 · Agree on a secret, the TLS 1.3 way</div>

# Both compute the same key, and nobody sends it

<FlowStage flow="ecdhe" />

<!--
This is Diffie-Hellman. I use tiny numbers so that you can check them.

[click] The browser picks a secret number: six. The server picks fifteen. New for every connection.

[click] Each side computes a half and sends it. Five to the power of six, modulo twenty-three, is eight. The server's half is nineteen. Eve sees both.

[click] Now each side takes its own secret and the other half. Both get two. The key was never on the wire.

[click] The server signs the handshake with its private key. That is the only job of the server key in TLS 1.3: proving identity.

[click] Then both delete their random numbers. If the server key is stolen later, the old recording stays closed. This is forward secrecy.
-->

---
clicks: 5
routeAlias: k-mitm
---

<div class="kicker">Keys 4 · Why we need certificates</div>

# Encrypted, but to whom?

<FlowStage flow="mitm" />

<!--
Now an active attacker: Mallory does not only listen. Mallory sits between the browser and the server.

[click] Without certificates, Mallory makes two connections. One key with the browser, another key with the server.

[click] Mallory opens each message, reads it, and locks it again. Both sides see encryption, and think all is fine.

[click] Now with certificates. Mallory can show the real certificate, because it is public. But Mallory has no server private key and cannot sign the handshake. The browser stops.

[click] So Mallory makes a certificate with the same name. Now the key fits, but no trusted CA signed it. The browser stops again.

[click] One way is left: get a CA into the victim's trust store. Then every check passes. Company inspection proxies work like this. The trust store is as important as the private keys.
-->

---
clicks: 5
routeAlias: k-csr
---

<div class="kicker">Keys 5 · The certificate request</div>

# The CA decides before it signs

<FlowStage flow="csr" />

<!--
What does the CA check? Five requests.

[click] The good one. The CSR has a name and a public key, and it is signed with the matching private key. This proves that the requester has the key. The CA also checks the name, then it signs.

[click] Somebody changes the name on the way. The signature of the CSR no longer fits. This is the real message from openssl: self-signature verify failure.

[click] A correct CSR for google dot com. The signature is fine, but it only proves the key. The CA must check the name too. The challenge fails.

[click] A greedy request: I also want to be a CA. A CSR is only a wish. The CA's policy decides. The result says CA false.

[click] And if the CA makes a mistake and signs google dot com? Our intermediates have name constraints. The client sees a perfect signature and still refuses. The error is from our lab.
-->

---
clicks: 5
routeAlias: k-sign
---

<div class="kicker">Keys 6 · How a CA signs</div>

# Fingerprint first, then the private key

<CaSigns />

<!--
What happens inside the CA? The values are from a real certificate of our lab.

[click] The CA writes the contents. Name and public key come from the request. Dates and usage come from the CA's policy.

[click] It computes a fingerprint, a hash. Always thirty-two bytes. No key is needed.

[click] It signs the fingerprint with the CA private key. This is the only secret step. Note: nothing is encrypted. Everybody can read a certificate.

[click] Contents plus signature: that is the certificate.

[click] Change one letter of the name, and the fingerprint is completely different. The signature no longer fits.
-->

---
clicks: 6
routeAlias: k-verify
---

<div class="kicker">Keys 7 · How a client verifies</div>

# The same fingerprint, and the CA's public key

<CertVerify />

<!--
Now the other side. The browser gets the certificate.

[click] It splits it: contents and signature.

[click] It computes the fingerprint again, by itself.

[click] Then one question: do the fingerprint, the signature and the CA's public key fit together? Yes. No call to the CA, this works offline.

[click] Scenario: somebody changed one letter in the name. New fingerprint, the signature does not fit. Error seven.

[click] Scenario: a fake CA with exactly the same name. Its key is different. Error twenty: the real issuer is not found. The name of the issuer proves nothing.

[click] And why do we believe the CA's public key? Because the root signed the CA's certificate. Same check, one level up. The root signs itself, so there the mathematics ends. We trust it because somebody put it into the trust store.
-->

---
clicks: 7
routeAlias: k-map
---

<div class="kicker">Keys 8 · The whole picture</div>

# Who holds which key?

<FlowStage flow="keymap" />

<!--
Now we put all keys into one picture. Many course drawings show this, and it is confusing because all the keys appear together.

[click] Pair one is the admin's SSH key. Only for login. It has nothing to do with certificates.

[click] Pair two is the web server's key.

[click] Pair three is the CA's key. The private half signs. The public half is already on the user's computer.

[click] The server sends a request with its public key.

[click] The CA signs it. That is the certificate.

[click] The user connects, gets the certificate, and checks it with the CA's public key.

[click] And finally both sides agree on one symmetric session key. Three pairs, one session key, each with one job.
-->

---
clicks: 5
routeAlias: k-theft
---

<div class="kicker">Keys 9 · A key is stolen</div>

# How far does the damage go?

<KeyTheft />

<!--
Which key was stolen? That makes a big difference.

[click] A session key: one connection. It is gone in a moment anyway.

[click] The server's private key: the thief can pretend to be this one name, until the certificate expires.

[click] The admin's SSH key: the thief is on the server, and can take the server key as well. Replace every key on that machine.

[click] The key of an intermediate CA: valid certificates for every name that this CA may sign. Here our name constraints help.

[click] The root key: everything. You have to change the trust store on every client. That is why the root key is offline, and why we have intermediates.
-->

---
clicks: 4
routeAlias: k-files
---

<div class="kicker">Keys 10 · The files on disk</div>

# Which file may I share?

<div class="tbl-card mt-2">
<table class="tbl">
<thead><tr><th>File</th><th>The text inside begins with</th><th>What it is</th><th>Share it?</th></tr></thead>
<tbody>
<tr v-click="1"><td class="strong mono">server.key</td><td class="mono">BEGIN … PRIVATE KEY</td><td>🔑 the private key</td><td><span class="chip red">never</span></td></tr>
<tr v-click="1"><td class="strong mono">server.csr</td><td class="mono">BEGIN CERTIFICATE REQUEST</td><td>name + 🔓 public key, for the CA</td><td><span class="chip green">yes</span></td></tr>
<tr v-click="2"><td class="strong mono">server.crt</td><td class="mono">BEGIN CERTIFICATE</td><td>the signed certificate</td><td><span class="chip green">yes</span></td></tr>
<tr v-click="2"><td class="strong mono">ca.crt</td><td class="mono">BEGIN CERTIFICATE</td><td>the CA's certificate, goes into trust stores</td><td><span class="chip green">yes, that is its job</span></td></tr>
<tr v-click="3"><td class="strong mono">ca.key</td><td class="mono">BEGIN … PRIVATE KEY</td><td>🔑 the CA's private key</td><td><span class="chip red">never, never</span></td></tr>
<tr v-click="3"><td class="strong mono">something.pem</td><td class="mono">look inside!</td><td>.pem is only a text format: a cert, a key, or both</td><td><span class="chip orange">it depends</span></td></tr>
</tbody>
</table>
</div>

<div v-click="4" class="mt-4">

```bash
openssl x509 -in server.crt -noout -subject -issuer -dates -ext subjectAltName   # read a certificate
openssl req  -in server.csr -noout -text -verify                                 # read and check a request
openssl verify -CAfile ca.crt server.crt                                         # did this CA sign it?
```

</div>

<p v-click="4" class="remember !mt-3">In a kubeadm cluster these files are in <span class="mono">/etc/kubernetes/pki/</span>: <span class="mono">ca.crt</span>, <span class="mono">ca.key</span>, <span class="mono">apiserver.crt</span>, <span class="mono">apiserver.key</span> …</p>

<!--
In practice you do not see keys, you see files. Which ones may you share?

[click] The key file: never. The request: yes, it holds only the public key.

[click] The certificate: yes, every client gets it. The CA certificate: yes, clients need it in the trust store.

[click] The CA's key: never. And a pem file can be anything. Look inside: the first line tells you.

[click] Three commands you will use every week. Read a certificate, check a request, verify a certificate against a CA. And if you learn for the CKA exam: kubeadm keeps these files in etc kubernetes pki.
-->

---
clicks: 6
routeAlias: k-quiz
---

<div class="kicker">Keys · Quiz</div>

# Which key do you use?

<KeyQuiz />

<!--
Six questions. Answer before I click.

[click] A secret for Bob: Bob's public key.

[click] Prove that you wrote something: your own private key.

[click] The CA signs: with the CA's private key.

[click] The browser checks: with the CA's public key.

[click] The server proves that the certificate is its own: the server's private key.

[click] One gigabyte of data: the symmetric session key. If you got these six, you understand the rest of this talk.
-->

---
clicks: 3
routeAlias: b0-words
---

<div class="kicker">Basics · Cheat sheet</div>

# Words you will hear today

<div class="gloss">
  <div v-click="1" class="g"><b>CA</b><span>signs certificates; vouches for names</span></div>
  <div v-click="1" class="g"><b>Root CA</b><span>self-signed; lives in the trust store; kept offline</span></div>
  <div v-click="1" class="g"><b>Intermediate CA</b><span>signed by the root; does the daily signing</span></div>
  <div v-click="1" class="g"><b>Leaf</b><span>the end certificate: a server, a client, a pod</span></div>
  <div v-click="2" class="g"><b>CSR</b><span>"please sign my public key for this name"</span></div>
  <div v-click="2" class="g"><b>SAN</b><span>the names in a cert; clients check these, not the CN</span></div>
  <div v-click="2" class="g"><b>Trust store / anchor</b><span>the roots (or CAs) a client believes</span></div>
  <div v-click="2" class="g"><b>Chain</b><span>leaf → intermediate → root, one signature per step</span></div>
  <div v-click="3" class="g mesh"><b>mTLS</b><span>both sides show a certificate</span></div>
  <div v-click="3" class="g edge"><b>ACME</b><span>a protocol to prove a name and get a cert automatically</span></div>
  <div v-click="3" class="g mesh"><b>SPIFFE ID</b><span>a workload's name: <span class="mono">spiffe://pki.lab/ns/app/sa/web</span></span></div>
  <div v-click="3" class="g int"><b>CRL / OCSP</b><span>"these certs are revoked"; only if the client asks</span></div>
</div>

<!--
One cheat sheet before we start the lab. You do not need to remember it. It is here to look back at.

[click] The four kinds of certificates: the CA, the root at the top, intermediates in the middle, and leaves at the bottom.

[click] The words around them: a CSR is the request. The SAN holds the names. A trust store, or trust anchor, is what a client believes. And a chain links a leaf to a root.

[click] And four words for the rest of today: mutual TLS, ACME, SPIFFE IDs for workloads, and revocation lists.

Now, the lab.
-->

---
clicks: 7
routeAlias: foundations
section: '1 · Foundations'
---

<div class="kicker">The big picture</div>

# The trust map

<TrustMap />

<!--
This is the whole lab on one slide. Each arrow is a TLS connection. The colour shows which CA secures it.

[click] My laptop calls the load balancer. That is the edge CA, and the certificate comes from ACME.

[click] The load balancer calls the Istio gateway with mutual TLS. Both sides use the internal CA.

[click] Inside the mesh, the sidecars talk with mutual TLS. That is the mesh CA.

[click] One path goes straight through, without decryption. We call it passthrough.

[click] A pod outside the mesh also needs to call in.

[click] And a mesh app calls a service outside the cluster.

[click] Under everything: the Kubernetes CA for the cluster itself, and one offline root above all of them.

Keep this map in mind. We will visit every arrow.
-->

---
clicks: 6
---

<div class="kicker">Foundations</div>

# How a client checks a chain

<ChainVerify />

<!--
Before we build anything: how does a client decide to trust a certificate?

[click] The server sends its leaf certificate.

[click] The leaf is signed by an intermediate.

[click] And the intermediate is signed by the root. The root must already be in the client's trust store. The server never makes it trusted.

[click] Then the client checks six things: signature, validity dates, name, key usage, CA flags and path length, and name constraints.

[click] Who sends what? The server sends the leaf and the intermediate. The client brings the root.

[click] And if the server forgets the intermediate, the chain breaks. This is the most common chain bug in real life. We will see it live twice.
-->

---
clicks: 6
---

<div class="kicker">Phase 1 · The ceremony</div>

# One root, four intermediates, one job each

<Hierarchy />

<!--
This is our hierarchy.

[click] At the top: Root R1. ECDSA P-384, ten years, encrypted key, offline. It signs only intermediates.

[click] Below it, four intermediates. One per purpose: the edge, Kubernetes, the mesh, and internal services.

[click] Each intermediate has name constraints. The edge CA may sign only names under pki.lab. The mesh CA only SPIFFE identities in our trust domain.

[click] Each one also has extended key usage and a lifetime. The edge CA can sign server certificates only.

[click] During the ceremony we test every rule with throwaway certificates. For example, the mesh CA signing an identity in another trust domain, spiffe://evil.lab: refused.

[click] And the most important rule: trust the narrowest anchor. The apiserver trusts only the Kubernetes CA, not the root. We will come back to this rule many times.
-->

---
clicks: 6
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make pki</span></div>

# The ceremony, checked by two verifiers

<TermReplay replay="ceremony" height="21rem" />

<!--
This is the real output of the ceremony script.

The root already exists, so the script keeps it. The key is encrypted at rest.

[click] The script prints the policy that is now inside each certificate. Not the config file: the certificate. That is what clients enforce.

[click] Every chain is verified twice: with OpenSSL, which is the library behind curl and HAProxy, and with Go, which is behind Kubernetes, cert-manager and istiod.

[click] The name constraints work. The edge CA tries to sign www.example.com. OpenSSL says "permitted subtree violation".

[click] Go says the same in its own words. The mesh CA cannot sign another trust domain.

[click] Extended key usage, path length, and the missing intermediate: all refused.

[click] And the narrowest anchor: a mesh certificate is refused by the apiserver, even though it has the same root. Fifty-seven checks, all green.
-->

---
clicks: 6
section: '2 · Platform'
---

<div class="kicker">Phase 2 · Kubernetes</div>

# Kubernetes is not one PKI, but four

<K8sDomains />

<!--
Now Kubernetes. We create the kind cluster with our own Kubernetes CA.

[click] The cluster CA. This one is ours. It signs the apiserver, the kubelets, and the admin.

[click] The etcd CA. Separate. etcd holds every Secret, so it trusts only its own CA.

[click] The front-proxy CA. Also separate, and we will see why in a second.

[click] And the service-account key. That is not a CA at all. It is a bare key pair that signs JWT tokens.

[click] Here is the important part. Kubernetes reads the user from the CN and the groups from the O of a client certificate. So whoever holds the cluster CA key can create a cluster-admin. The CA key IS cluster-admin.

[click] And there is no revocation. We delete the certificate signing request, and the certificate still works.
-->

---
clicks: 6
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make demo-k8s-pki</span></div>

# Four trust domains, proven

<TermReplay replay="k8s" height="21rem" />

<!--
The demo, step by step.

kubeadm lists every certificate and its CA. Our CA is "ca". etcd and front-proxy are self-signed by kubeadm.

[click] The missing intermediate, live. The apiserver sends only its leaf. With the root alone, curl fails. With the intermediate as the anchor, it works. That is why kubectl's kubeconfig contains the intermediate.

[click] etcd refuses a certificate from the cluster CA. Good.

[click] The front-proxy certificate: the apiserver believes the headers. With that certificate, mallory is now in system:masters. That is why this CA must be separate.

[click] We sign mallory with the Kubernetes CA key on the laptop. Cluster-admin. The same subject from the mesh CA: 401. The narrow anchor works.

[click] The kubelet serving certificates are self-signed, and nobody checks them in a default setup.

[click] And the CSR API: alice gets a certificate. We delete the request. The certificate still works. No revocation.
-->

---
clicks: 7
---

<div class="kicker">Phase 3 · The edge</div>

# ACME: prove the name, get a 10-minute cert

<AcmeFlow />

<!--
Now the edge. A virtual machine runs HAProxy. lego is the ACME client, step-ca is our online CA.

[click] lego creates an account and a new order for app.pki.lab.

[click] step-ca answers with a challenge: put this token at this URL.

[click] lego serves the token, and step-ca connects to the name itself, on port 80, to fetch it. HAProxy passes that request to lego. This proves control of the name. That is the whole idea of ACME. The next slide shows the ports.

[click] lego sends the CSR. The private key never leaves the VM.

[click] step-ca returns a certificate. It lives for ten minutes.

[click] The deploy hook puts the new certificate into HAProxy through the runtime API. No reload, no dropped request.

[click] And a systemd timer does all of this again at about half the life, every few minutes.
-->

---
clicks: 5
routeAlias: acme-ports
---

<div class="kicker">Phase 3 · Ports and networking</div>

# Who connects to whom, on which port?

<AcmePorts />

<!--
The same ACME order, but now we look at the network.

[click] First, lego on the VM talks to the ACME API. That is normal HTTPS, from the VM out to step-ca on port 9000. This port is our choice. Let's Encrypt uses 443.

[click] For the challenge, step-ca does not ask lego where to connect. It asks DNS: where is app dot pki dot lab? It checks the name, not the client.

[click] Then step-ca connects to that address on TCP port 80. Plain HTTP. Port 80 is written into the ACME standard: "MUST be sent to TCP port 80". There is no setting for it, not in step-ca and not at Let's Encrypt.

[click] On the VM, HAProxy owns port 80. It sends only the challenge path to lego, which listens on 127.0.0.1, port 8888. Everything else on port 80 is redirected to HTTPS.

[click] What can go wrong? If a firewall or NAT blocks port 80, the challenge fails and you get no certificate. And port 8888 is only on loopback: from outside the VM, nobody can reach it. The CA never tries it anyway.
-->

---
clicks: 3
routeAlias: acme-ports-rules
---

<div class="kicker">Phase 3 · Ports and networking</div>

# Is port 80 hard-coded? Yes for the CA, no for you

<div class="grid grid-cols-2 gap-4 mt-3">
  <div v-click="1" class="card !p-4" style="border-top: 5px solid var(--red)">
    <h3>🔒 Fixed by the standard</h3>
    <div class="portrow"><span class="pn">80</span><div><b>http-01</b>: the CA connects to TCP 80, plain HTTP <small>RFC 8555 §8.3: "MUST be sent to TCP port 80"</small></div></div>
    <div class="portrow"><span class="pn">443</span><div><b>tls-alpn-01</b>: the CA connects to TCP 443 <small>RFC 8737: "MUST use TCP port 443"</small></div></div>
    <div class="portrow"><span class="pn">—</span><div><b>dns-01</b>: no inbound port. The CA reads a TXT record <span class="mono">_acme-challenge.&lt;name&gt;</span></div></div>
    <div class="portrow"><span class="pn">↪</span><div><b>redirects</b>: the CA should follow them <small>Let's Encrypt: max 10, only to ports 80 or 443</small></div></div>
  </div>
  <div v-click="2" class="card !p-4" style="border-top: 5px solid var(--green)">
    <h3>🛠 Your choice</h3>
    <div class="portrow"><span class="pn">9000</span><div><b>ACME API</b>: any URL and port <small>step-ca <span class="mono">"address": ":9000"</span> · Let's Encrypt 443</small></div></div>
    <div class="portrow"><span class="pn">8888</span><div><b>where the client listens</b> <small>lego default <span class="mono">--http.address ":80"</span> · ours <span class="mono">127.0.0.1:8888</span></small></div></div>
    <div class="portrow"><span class="pn">⇄</span><div><b>how port 80 reaches it</b> <small>a proxy (ours: HAProxy), a webroot folder, NAT / port forwarding</small></div></div>
    <div class="portrow"><span class="pn">?</span><div><b>open port 80 at all?</b> <small>no inbound access possible → use dns-01</small></div></div>
  </div>
</div>

<div v-click="3" class="card !p-3 mt-4 flex gap-4 items-center" style="background: var(--navy); color: #e8ecf5">
  <span class="text-2xl">💡</span>
  <div class="text-sm"><b style="color:#ffd479">"Does ACME open port 80?"</b> No. The CA opens nothing on your side: it <b>connects to</b> port 80. Your ACME client may listen there (lego does, by default), or something already on port 80 forwards the challenge to it. Our HAProxy redirects all other port-80 traffic to HTTPS, so port 80 serves no content.</div>
</div>

<!--
So: is port 80 hard-coded? Yes, for the side that checks.

[click] The ACME standard fixes the port. For http-01, the CA connects to port 80. For tls-alpn-01, to port 443. dns-01 needs no inbound port at all: the CA reads a TXT record. And the CA may follow redirects; Let's Encrypt only to port 80 or 443. That is why you cannot run the challenge on port 8080: a client could then prove a name with any port it controls on that machine.

[click] Everything else is your choice. The ACME API can be on any URL and port: ours is 9000. lego listens on port 80 by default, but you can move it: we use 127.0.0.1, port 8888. And something must bring port 80 to it: a proxy, a web root folder, or port forwarding. If you cannot open port 80 at all, use dns-01.

[click] So the short answer: ACME does not open port 80. The CA connects to it. Your client listens, or your load balancer forwards. In our lab, port 80 only answers challenges and redirects to HTTPS.
-->

---
clicks: 5
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make demo-edge</span></div>

# Short-lived certs only work if renewal is boring

<TermReplay replay="edge" height="21rem" />

<!--
The edge demo.

HAProxy sends two certificates: the leaf and the edge intermediate. Never the root.

[click] The leaf: exactly one name, server use only, eleven minutes. step-ca backdates it by one minute against clock skew.

[click] Three classic mistakes from the client side: no root, a name that is not in the certificate, an IP address.

[click] How it got there: the step-ca log shows the order, the challenge and the finalize.

[click] Then we wait for the renewal, with one request per second running.

[click] New serial, deployed through the runtime API. 182 requests, zero failed.
-->

---
clicks: 7
---

<div class="kicker">Phase 4 · cert-manager</div>

# Declare what you need; cert-manager owns the how

<CertManagerFlow />

<!--
Inside the cluster, cert-manager issues certificates for us.

[click] You write a Certificate resource: names, key type, usages, lifetime.

[click] cert-manager creates a key and a CertificateRequest. That is the CSR.

[click] A ClusterIssuer signs it. In our lab, this issuer is the internal CA, and its key is in a Kubernetes Secret. Be careful: that Secret IS the CA.

[click] The result is a Secret with the key, the certificate, and ca.crt. Note: ca.crt is the root, not the intermediate. That will matter in phase 6.

[click] cert-manager renews it before it expires, with a new key each time if you ask for it.

[click] A trap: we ask for www.google.com. cert-manager says Ready, True. But no client accepts it, because the name constraints are checked by verifiers, not by the issuer.

[click] And trust-manager copies our root into every namespace that asks for it, with a label. Trust is opt-in.
-->

---
clicks: 5
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make demo-certmanager</span></div>

# Defaults are policy too

<TermReplay replay="certmanager" height="21rem" />

<!--
The cert-manager demo.

A Certificate becomes a CertificateRequest, and then a Secret with three keys.

[click] A Certificate with only a name gets the defaults: RSA 2048, ninety days, and no extended key usage at all. So it works as server and as client. Defaults are policy. Set them yourself.

[click] The www.google.com request: Ready, True.

[click] Go and OpenSSL both refuse it. To stop the request itself, you need cert-manager's approver-policy.

[click] Forced renewal: a new serial and a new public key.

[click] And trust-manager: without the bundle the pod cannot call the edge. With the bundle, it works.
-->

---
clicks: 6
section: '3 · Mesh & flows'
---

<div class="kicker">Phase 5 · The mesh</div>

# A workload identity is a ServiceAccount

<MeshIdentity />

<!--
Now Istio. Every sidecar has a certificate.

[click] It has no useful subject. The identity is in the URI: trust domain, namespace, service account. The pod name and the IP do not matter.

[click] How does the sidecar get it? The agent sends a CSR together with its service account token. The CA checks the token with the apiserver, and then signs exactly that identity.

[click] Option one: the plug-in CA. istiod itself holds the mesh CA key in a Secret, and signs certificates for 24 hours.

[click] Option two: istio-csr. The key moves to cert-manager. istiod has no CA key anymore. Certificates live for one hour.

[click] We migrated from one to the other with traffic running. 83 requests, zero failed. The root did not change, so old and new certificates trust each other.

[click] One finding. istiod's cluster role can read every Secret in the cluster. It no longer uses the key, but it can still read it. If that matters to you, keep CA keys out of Secrets.
-->

---
clicks: 5
---

<div class="kicker">Phase 5 · STRICT</div>

# A name is only true if the right CA signed it

<StrictGate />

<!--
The web app runs with STRICT mutual TLS. Three callers try to reach it.

[click] A mesh client with its SPIFFE certificate: 200. The app even sees who called, in the XFCC header.

[click] A legacy pod without a sidecar sends plain HTTP: connection reset. STRICT works.

[click] Now an attacker. A pod outside the mesh, with a certificate from the internal CA, and the SPIFFE name of the client. Result: 200. Why? The sidecars trust Root R1. And the internal CA is also under R1. Its name constraints only cover DNS names, so URIs are free.

[click] The fix: the mesh trusts only the mesh intermediate. Now the forged certificate gets "unknown CA".

[click] The rule: an identity is a name plus an issuer. Trust the narrowest anchor that works.
-->

---
clicks: 5
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make demo-mesh</span></div>

# SPIFFE, STRICT, XFCC, and a forged identity

<TermReplay replay="mesh" height="21rem" />

<!--
The mesh demo.

We are in istio-csr mode. istiod does not sign anything.

[click] The workload certificate: the SPIFFE URI, both key usages, one hour.

[click] From outside the mesh, plain HTTP is reset. A TLS client sees the request for a client certificate.

[click] XFCC: inside the mesh we see the client. Through the load balancer we see two hops: the gateway saw the load balancer, and web saw the gateway.

[click] And the finding: a certificate from the internal CA passes STRICT as app/client.

[click] After the lifecycle demo narrows the anchor, the same certificate gets "unknown CA". Fixed.
-->

---
clicks: 5
---

<div class="kicker">Phase 6 · Crossing boundaries</div>

# Count the TLS sessions

<BoundaryFlows />

<!--
Now traffic crosses boundaries. Each arrow is one TLS session.

[click] Re-encrypt: the laptop to the load balancer with the edge CA. The load balancer to the gateway with mutual TLS and the internal CA. The gateway to web with the mesh CA. Three sessions, three CAs.

[click] The XFCC header records one entry per hop.

[click] Passthrough: one TLS session from the laptop to the pod. The load balancer and the gateway only read the server name. No headers, no inspection. The pod owns its key.

[click] A pod outside the mesh: give it a real certificate and send it through the gateway. Do not switch the mesh to PERMISSIVE.

[click] Egress: the app sends plain HTTP, and its sidecar adds the client certificate. Simple for the app. The price is an RBAC permission, as we will see.
-->

---
clicks: 6
---

<div class="kicker">Phase 6 · The gateway</div>

# Two locks: the issuer and the name

<GatewayBouncer />

<!--
The gateway requires a client certificate. Five callers.

[click] No client certificate: "certificate required".

[click] A mesh certificate. It chains to our root, but the gateway trusts only the internal CA: "unknown CA".

[click] A Kubernetes CA certificate with an allowed name: also "unknown CA". Wrong issuer.

[click] The internal CA with a name that is not on the list: "certificate unknown".

[click] The internal CA with the name lb.pki.lab: 200. Both locks say yes.

[click] Now the lesson. We delete the separate CA Secret for the gateway. Envoy quietly falls back to ca.crt from the certificate Secret, and that is the root. Now the Kubernetes CA certificate gets in. Only the name list still protects us.
-->

---
clicks: 6
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make demo-flows</span></div>

# Re-encrypt, passthrough, out-of-mesh, egress

<TermReplay replay="flows" height="21rem" />

<!--
The flows demo.

Re-encrypt: the laptop sees the edge certificate; the load balancer presents its internal certificate to the gateway.

[click] The five callers, with the exact TLS alerts.

[click] Without the separate CA Secret, the Kubernetes CA certificate gets through.

[click] Passthrough: the laptop sees the pod's own certificate. No X-Forwarded-For, because nobody in the middle can add a header.

[click] The legacy pod through the gateway with its own certificate: 200, and the app sees who called. PERMISSIVE also gives 200, but no identity at all.

[click] Egress: the external service sees the client's certificate. Without the DestinationRule, it refuses.

[click] And the price: to use a credential at a sidecar, the app's service account must be allowed to list Secrets. Including other private keys in that namespace.
-->

---
clicks: 5
section: '4 · Operations'
---

<div class="kicker">Phase 7 · Rotation</div>

# Overlap, switch, retire

<RotationDance />

<!--
Intermediates expire too. How do we replace the mesh CA with traffic running?

[click] First a small ceremony: the root signs a new mesh intermediate, G2.

[click] Overlap: every peer must trust G2 before anybody uses it. Here the anchor list gets G2 next to G1.

[click] Switch: cert-manager's issuer Secret now holds G2. We restart istio-csr and istiod.

[click] The workloads get new certificates, one by one. Old and new talk to each other during the overlap.

[click] Retire: G1 leaves the anchor list. A G1 certificate is refused. Six rounds, there and back again: zero failed requests.
-->

---
clicks: 5
---

<div class="kicker">Phase 7 · Revocation</div>

# Revocation only helps a client that asks

<RevocationCRL />

<!--
What if a key leaks?

[click] lego revokes the certificate. step-ca puts the serial into its revocation list.

[click] curl, with only the root: 200. curl does not look at the revocation list. Go does not. Browsers mostly do not.

[click] Only when we give curl the list explicitly: "certificate revoked".

[click] So the real defence is a short life. A ten-minute certificate: when the key leaks, the risk ends at the next renewal.

[click] And a gotcha we hit: OpenSSL refused our revocation list with "different CRL scope". The list and the certificate must name the same distribution point.
-->

---
clicks: 5
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make demo-lifecycle</span></div>

# Renew, revoke, narrow, rotate

<TermReplay replay="lifecycle" height="21rem" />

<!--
The lifecycle demo.

cert-manager renews the gateway certificate. The gateway serves the new one without a restart.

[click] Revocation: plain curl still says 200. With the revocation list: revoked.

[click] We fix the phase 5 finding: the mesh trusts only the mesh CA. Zero failed requests during the switch. The forged certificate is refused.

[click] A mini ceremony for G2.

[click] Overlap, switch, retire. Zero failed requests in each step.

[click] The retired G1 is refused. And we rotate back, again with zero failures.
-->

---
clicks: 8
---

<div class="kicker">Phase 7 · The failure gallery</div>

# Eight ways to break TLS, and what they look like

<FailureGallery />

<!--
The failure gallery. Each card is one mistake, and on the back, the real error message. Learn to recognise them.

[click] Expired. curl: "certificate has expired". Renewal failed, or never reached the server.

[click] The wrong name. The CN is ignored, only the subject alternative names count. Fix the list. Never use "-k".

[click] The missing intermediate: "unable to get local issuer certificate". The server must send the full chain.

[click] An untrusted root. Sending a root does not make it trusted.

[click] The wrong key usage: "unsuitable certificate purpose". At the gateway: "unsupported certificate".

[click] Clock skew: "not yet valid". Check NTP on both sides.

[click] No client certificate at a mutual TLS server: "certificate required". curl sometimes only says "broken pipe". Use openssl s_client to see the alert.

[click] An expired client certificate. The gateway counts all of these in its Envoy statistics.
-->

---
clicks: 7
class: replay
---

<div class="flex items-center gap-3"><span class="demo-badge"><span class="dot" />REPLAY</span><span class="kicker !mb-0">make demo-failures</span></div>

# Same mistakes, real errors

<TermReplay replay="failures" height="21rem" />

<!--
The failure demo builds each mistake against a throwaway server, or against the gateway.

[click] The wrong name.

[click] The missing intermediate.

[click] The untrusted root.

[click] The wrong key usage, on both sides.

[click] Clock skew.

[click] No client certificate, and an expired client certificate.

[click] And the server side: the gateway's counters went up. That is a ready-made metric for your dashboards.
-->

---
clicks: 5
---

<div class="kicker">What surprised us</div>

# Five findings from the lab

<div class="findings mt-4">
  <div v-click="1" class="fd"><span class="n">1</span><div><b>The mesh anchor was the root.</b> The Internal CA could mint a SPIFFE identity. Fix: <span class="mono">istio-root-ca</span> = Mesh CA only.</div></div>
  <div v-click="2" class="fd"><span class="n">2</span><div><b>cert-manager's <span class="mono">ca.crt</span> is the root.</b> The gateway falls back to it when <span class="mono">-cacert</span> is missing. Always set the client CA explicitly.</div></div>
  <div v-click="3" class="fd"><span class="n">3</span><div><b>A sidecar <span class="mono">credentialName</span> needs <span class="mono">list secrets</span></b> for the app's ServiceAccount. Keep those Secrets in their own namespace.</div></div>
  <div v-click="4" class="fd"><span class="n">4</span><div><b>HAProxy has no partial chain.</b> An intermediate as <span class="mono">ca-file</span> fails: use the root + <span class="mono">verifyhost</span>. Envoy, Go and curl accept an intermediate.</div></div>
  <div v-click="5" class="fd"><span class="n">5</span><div><b>A CRL is useless unless the client asks</b>, and OpenSSL rejects it if the distribution points do not match (<span class="mono">different CRL scope</span>).</div></div>
</div>

<!--
Five things surprised me while I built this.

[click] The mesh trusted the root. So another CA under the same root could create mesh identities. The fix is a narrow anchor.

[click] cert-manager puts the root into ca.crt. If you forget the separate client CA, the gateway trusts the whole root.

[click] To use a credential at a sidecar, the app must be allowed to list Secrets. Put those Secrets in a separate namespace.

[click] HAProxy does not accept an intermediate as the only trust anchor. Envoy, Go and curl do. Different tools, different rules.

[click] And revocation lists only help when the client asks for them, and only when they match the certificate exactly.
-->

---
class: navy
clicks: 5
---

<div class="kicker">Takeaways</div>

# Five rules to take home

<div class="rules mt-6">
  <div v-click="1" class="rl"><span>1</span>One CA per purpose. A leak or a rotation stays in one domain.</div>
  <div v-click="2" class="rl"><span>2</span>Trust the narrowest anchor that works, not the root.</div>
  <div v-click="3" class="rl"><span>3</span>Short lives + automatic renewal beat revocation.</div>
  <div v-click="4" class="rl"><span>4</span>Identity = name + issuer. Check both, everywhere.</div>
  <div v-click="5" class="rl"><span>5</span>Rehearse rotation and failures before you need them.</div>
</div>

<div v-click="5" class="mt-8 text-sm muted">The lab: <span class="mono">make up</span> · <span class="mono">make demo-*</span> · docs in <span class="mono">doc/</span> · every script ends with PASS/FAIL checks</div>

<!--
Five rules to take home.

[click] One CA per purpose. A leak or a rotation stays inside one domain.

[click] Trust the narrowest anchor that works. Not the root.

[click] Short lifetimes with automatic renewal are better than revocation.

[click] An identity is a name plus an issuer. Check both.

[click] And rehearse rotation and failures before you need them.

The whole lab is reproducible with one command. Every script ends with pass and fail checks, so you can try it yourself.

Thank you. Questions?
-->

---
layout: center
class: navy
---

<div class="text-center">
  <div class="text-7xl mb-6" v-motion :initial="{ scale: 0.4, opacity: 0 }" :enter="{ scale: 1, opacity: 1 }">🔐</div>
  <h1 class="!text-5xl">Questions?</h1>
  <p class="muted mt-4">Backup slides: <Link to="backup-index" class="!text-[#ffd479]">index →</Link></p>
</div>

<!--
Thank you. I am happy to take questions. I also have backup slides for details: key locations, versions, and the configuration behind each finding.
-->

---
routeAlias: backup-index
section: 'Backup'
---

<div class="kicker">Backup</div>

# Backup index

<div class="grid grid-cols-2 gap-3 mt-6 backup-idx">
  <Link to="b-keys" class="card !p-3">🔑 Where the private keys are</Link>
  <Link to="b-versions" class="card !p-3">📦 Versions and pinned binaries</Link>
  <Link to="b-make" class="card !p-3">🛠 make targets</Link>
  <Link to="b-gateway" class="card !p-3">🚪 Gateway MUTUAL: the YAML</Link>
  <Link to="b-egress" class="card !p-3">↗ Egress: ServiceEntry + DestinationRule + RBAC</Link>
  <Link to="b-haproxy" class="card !p-3">⚖ HAProxy: SNI router and re-encrypt</Link>
  <Link to="b-csr" class="card !p-3">🧾 istio-csr and the narrow anchor</Link>
  <Link to="b-stats" class="card !p-3">📈 Envoy TLS counters and expiry metric</Link>
</div>

---
routeAlias: b-keys
---

<div class="kicker">Backup</div>

# Where the private keys are

<div class="text-sm keys-tbl">

| What | Where | Protected by |
| --- | --- | --- |
| Root R1 key | <span class="mono">pki/root/root.key</span> | AES-256 + passphrase in <span class="mono">secrets/root.pass</span>, mode 0600 |
| Intermediate keys | <span class="mono">pki/&#123;edge,kubernetes,mesh,internal,mesh-g2&#125;/*.key</span> | mode 0600 |
| Edge CA in step-ca | container <span class="mono">pki-ca</span> (copied from <span class="mono">pki/edge</span>) | step-ca password in <span class="mono">secrets/</span> |
| Internal / Mesh CA in cluster | Secrets <span class="mono">cert-manager/internal-ca</span>, <span class="mono">cert-manager/mesh-ca</span> | RBAC only: the Secret IS the CA |
| Kubernetes CA in cluster | <span class="mono">/etc/kubernetes/pki/ca.key</span> on the control plane | node access = cluster-admin |
| Edge leaf keys | VM <span class="mono">/var/lib/lego/</span>, <span class="mono">/etc/haproxy/certs/</span> | generated on the VM, never left it |
| cert-manager leaf keys | Secrets (gateway, pt, clients); <span class="mono">lb-client</span> + <span class="mono">ext</span> copied to the VM | RBAC; a sidecar <span class="mono">credentialName</span> needs <span class="mono">list secrets</span> |
| kubeconfig | <span class="mono">.kube/config</span> | admin client cert inside |

</div>

<p class="remember mt-4"><span class="mono">.gitignore</span> covers <span class="mono">*.key</span>, <span class="mono">secrets/</span>, <span class="mono">.kube/</span> and <span class="mono">build/</span>. The ceremony checks this before the first key exists.</p>

---
routeAlias: b-versions
---

<div class="kicker">Backup</div>

# Versions (pinned in <span class="mono">./bin</span> and the scripts)

<div class="grid grid-cols-2 gap-6 mt-4 text-sm">
<div>

| Component | Version |
| --- | --- |
| Kubernetes (kind node) | v1.36.4 |
| Istio (Helm, native sidecars) | 1.32.1 |
| istio-csr | v0.20.0 |
| cert-manager | v1.21.3 |
| trust-manager | v0.26.0 |

</div>
<div>

| Component | Version |
| --- | --- |
| step-ca | 0.30.2 |
| lego | v5.10.0 |
| HAProxy | 3.4.9 (LTS) |
| VM | multipass, Ubuntu 26.04 |
| OpenSSL (laptop) | 3.5.5 |

</div>
</div>

---
routeAlias: b-make
---

<div class="kicker">Backup</div>

# make targets

```bash
make up              # ceremony, kind, edge (VM + step-ca + DNS), cert-manager, istio, flows  (all with checks)
make down            # stop the VM, delete the cluster and the containers (keys stay)
make clean           # also delete the VM, the network, build/ and bin/ (keys stay; make clean-pki CONFIRM=yes)

make demo-k8s-pki    # four trust domains, CA key = cluster-admin, no revocation     (24 checks)
make demo-edge       # chain, SAN/EKU, ACME http-01, renewal under traffic            (16 checks)
make demo-certmanager# defaults, Ready≠valid, key rotation, trust-manager             (16 checks)
make demo-mesh       # SPIFFE, STRICT, XFCC, the forged identity                       (13 checks)
make demo-flows      # re-encrypt, five callers, -cacert, passthrough, legacy, egress (19 checks)
make demo-lifecycle  # renew, revoke (CRL), narrow anchor, rotate G1→G2 and back      (29 checks)
make demo-failures   # the failure gallery, client and server side                    (16 checks)
```

---
routeAlias: b-gateway
---

<div class="kicker">Backup</div>

# Gateway MUTUAL: issuer and names

```yaml {all|9-10|11-12|14-18}
apiVersion: networking.istio.io/v1
kind: Gateway
metadata: { name: pki-gw, namespace: app }
spec:
  selector: { istio: ingressgateway }
  servers:
  - port: { number: 443, name: https-mutual, protocol: HTTPS }
    hosts: [gw.pki.lab, app.pki.lab]
    tls:
      mode: MUTUAL
      credentialName: gw-pki-lab-tls        # + Secret gw-pki-lab-tls-cacert = Internal CA (wins over ca.crt)
      subjectAltNames: [lb.pki.lab, curl.legacy.svc.cluster.local]
  - port: { number: 443, name: tls-passthrough, protocol: TLS }
    hosts: [pt.pki.lab]
    tls: { mode: PASSTHROUGH }               # VirtualService tls.match.sniHosts -> secure.app:8443
```

<p class="text-sm muted">Without <span class="mono">-cacert</span> the client CA is <span class="mono">ca.crt</span> from cert-manager: the root.</p>

---
routeAlias: b-egress
---

<div class="kicker">Backup</div>

# Egress with a client certificate

```yaml {all|1-6|8-12|14-24}
# 1. RBAC first: istiod checks it with a SubjectAccessReview and caches the "no"
kind: Role            # sidecar-credential-reader, namespace app
rules: [{ apiGroups: [""], resources: [secrets], verbs: [list] }]   # get by name is NOT enough
---
kind: RoleBinding     # -> ServiceAccount app/client
---
kind: ServiceEntry    # ext.pki.lab: port 80 HTTP -> targetPort 8443, MESH_EXTERNAL, resolution DNS
---
kind: DestinationRule
spec:
  host: ext.pki.lab
  workloadSelector: { matchLabels: { app: client } }   # required for credentialName at a sidecar
  trafficPolicy:
    portLevelSettings:
    - port: { number: 80 }
      tls:
        mode: MUTUAL
        credentialName: ext-client          # Secret app/ext-client (+ ext-client-cacert = Internal CA)
        sni: ext.pki.lab
        subjectAltNames: [ext.pki.lab]
```

---
routeAlias: b-haproxy
---

<div class="kicker">Backup</div>

# HAProxy: route on SNI, then terminate or pass

```txt {all|1-5|7-9|11-13}
frontend tls_router                      # mode tcp, :443
  tcp-request inspect-delay 5s
  tcp-request content accept if { req_ssl_hello_type 1 }
  use_backend pt_passthrough if { req_ssl_sni -i pt.pki.lab }
  default_backend to_terminate           # -> abns@tls-terminate, send-proxy-v2

frontend https                           # bind abns@tls-terminate accept-proxy ssl crt app.pki.lab.pem
  http-request return status 200 content-type text/plain lf-string "pki-lb: hello…" if { path /lb }
  default_backend gw_mtls

backend gw_mtls
  server gw gw.pki.lab:443 ssl verify required ca-file /etc/haproxy/pki/root.crt \
         verifyhost gw.pki.lab sni str(gw.pki.lab) crt /etc/haproxy/pki/lb-client.pem
```

<p class="text-sm muted"><span class="mono">ca-file</span> = the root: HAProxy (OpenSSL without partial chain) fails with an intermediate (503, SC--).</p>

---
routeAlias: b-csr
---

<div class="kicker">Backup</div>

# istio-csr and the narrow anchor

<div class="grid grid-cols-2 gap-6 mt-2 text-sm">
<div>

**istio-csr** (Helm, namespace istio-system)

- `issuerRef: ClusterIssuer mesh-ca` (Secret `cert-manager/mesh-ca`)
- workload certs: 1 h (istio-csr default)
- serves `istiod-tls` for istiod's own gRPC endpoint
- istiod: `ENABLE_CA_SERVER=false`, `caAddress = cert-manager-istio-csr.istio-system.svc:443`

</div>
<div>

**Anchor**: `rootCAFile` ← Secret `istio-root-ca` (pinned, against signer hijacking)

- `root`: R1 → every CA under R1 can mint a SPIFFE ID
- `mesh`: Mesh CA G1 only → forged cert = `unknown ca`
- rotation G1→G2: anchor `G1+G2` → switch issuer → `G2`
- `MESH_ANCHOR=root|mesh|keep make istio-csr`

</div>
</div>

---
routeAlias: b-stats
---

<div class="kicker">Backup</div>

# Envoy TLS counters: the server side of failures

```yaml
# k8s/istio/gateway-values.yaml: Istio does not export listener TLS stats by default
podAnnotations:
  proxy.istio.io/config: |
    proxyStatsMatcher:
      inclusionRegexps: ["listener\\..*\\.ssl\\..*"]
```

```txt
listener.0.0.0.0_443.ssl.fail_verify_error       5 -> 7   # +2: wrong EKU, expired client cert
listener.0.0.0.0_443.ssl.fail_verify_no_cert     2 -> 4   # +2: no client cert (openssl + curl)
listener.0.0.0.0_443.ssl.certificate.<secret>.expiration_unix_time_seconds   # alert at renewBefore
```
