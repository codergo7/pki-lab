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

<div class="grid grid-cols-4 gap-4 mt-6">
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

[click] First, the foundations: a map of the lab, how a client checks a chain, and the ceremony that creates our CAs.

[click] Then the platform: Kubernetes and its own PKI, the edge with ACME, and cert-manager.

[click] Then the mesh: workload identities, strict mutual TLS, and what happens when traffic crosses a boundary.

[click] And at the end, operations: renewal, revocation, rotation, and a gallery of failures.

[click] Each live demo has a replay slide right after it. If the demo breaks, we still see the real output.
-->

---
clicks: 7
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

[click] lego writes the token, and HAProxy serves it on port 80.

[click] step-ca connects to the name itself and fetches the token. This proves control of the name. That is the whole idea of ACME.

[click] lego sends the CSR. The private key never leaves the VM.

[click] step-ca returns a certificate. It lives for ten minutes.

[click] And a systemd timer renews it at half its life, and swaps it into HAProxy through the runtime API. No reload, no dropped request.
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
