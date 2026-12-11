SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

# ---- Pinned versions (checked 2026-12-11, see doc/00-plan.md) ----
KIND_VERSION                ?= v0.33.0
# cert-manager v1.21 supports Kubernetes 1.33-1.36 and Istio 1.32 supports 1.33-1.37,
# so the node image is 1.36 (not kind's default 1.37)
K8S_NODE_IMAGE              ?= kindest/node:v1.36.4@sha256:099e049362a1526b2db71494e1947aae99bd16290d7c895f2b7ea312e3cbfaed
ISTIO_VERSION               ?= 1.32.1
CERT_MANAGER_VERSION        ?= v1.21.3
TRUST_MANAGER_VERSION       ?= v0.26.0
ISTIO_CSR_VERSION           ?= v0.20.0
STEP_CA_VERSION             ?= 0.30.2
STEP_CLI_VERSION            ?= 0.31.0
STEP_ISSUER_VERSION         ?= v0.12.0
HAPROXY_BRANCH              ?= 3.4
LEGO_VERSION                ?= v5.10.0
COREDNS_VERSION             ?= 1.15.0
CLOUD_PROVIDER_KIND_VERSION ?= v0.12.0
# Edge certificates (ACME): short so renewal is visible in a demo; lego renews at ~half the lifetime
EDGE_CERT_DURATION          ?= 10m

CLUSTER    ?= pki-lab
DOMAIN     ?= pki.lab
export KUBECONFIG := $(CURDIR)/.kube/config
export PATH := $(CURDIR)/bin:$(PATH)

.PHONY: help tools up down clean clean-pki ceremony show-pki versions cluster cluster-delete demo-k8s-pki ceremony-auto tools-edge edge demo-edge vm-shell certmanager demo-certmanager tools-istio istio istio-csr demo-mesh flows demo-flows demo-lifecycle demo-failures slides slides-build slides-check

help:
	@echo "PKI lab targets"
	@echo "  make up            Build the whole lab: ceremony, edge, cluster, cert-manager, Istio (5A then 5B), flows (~10 min)"
	@echo "  make down          Delete the cluster, stop the VM and the containers; keep the PKI and the VM"
	@echo "  make clean         down + delete the VM, the lab network, build/ and bin/; keep keys and certificates"
	@echo "  make clean-pki CONFIRM=yes   DELETE all CA keys and certs (a new root next time)"
	@echo
	@echo "Phase 1: root + intermediates"
	@echo "  make tools         Build bin/x509check (Go crypto/x509 verifier)"
	@echo "  make ceremony      Root ceremony: create root, sign intermediates, prove the policy (AUTO=1: no pauses)"
	@echo "                     FORCE=mesh,edge re-signs those intermediates with their existing keys"
	@echo "  make show-pki      One block per CA: subject, expiry, constraints"
	@echo "  make versions      Show the pinned versions"
	@echo
	@echo "Phase 2: kind with our Kubernetes CA"
	@echo "  make cluster       Create kind cluster $(CLUSTER) on Docker network pki-lab (172.30.0.0/24)"
	@echo "  make demo-k8s-pki  Explore Kubernetes' own PKI: 4 trust domains, kubelet, CSR API (AUTO=1: no pauses)"
	@echo "  make cluster-delete  Delete the $(CLUSTER) cluster only (keeps the PKI)"
	@echo
	@echo "Phase 3: the edge (DNS + step-ca + LB VM + ACME)"
	@echo "  make tools-edge    Download pinned step CLI and lego into bin/"
	@echo "  make edge          Create/update VM pki-lb, containers pki-dns + pki-ca, first ACME order (AUTO=1)"
	@echo "  make demo-edge     Client -> LB demo: chain, SANs, EKU, live renewal without a dropped request"
	@echo "  make vm-shell      Shell on the LB VM"
	@echo
	@echo "Phase 4: cert-manager + trust-manager"
	@echo "  make certmanager   Install cert-manager + trust-manager, Internal CA ClusterIssuer, Bundle, gateway cert (AUTO=1)"
	@echo "  make demo-certmanager  Defaults, Ready-but-invalid, renewal with key rotation, trust bundles in pods"
	@echo
	@echo "Phase 5: Istio with our Mesh CA"
	@echo "  make tools-istio   Download pinned istioctl into bin/"
	@echo "  make istio         5A: plug-in CA (cacerts), STRICT mTLS, apps, gateway SIMPLE (also rolls back from istio-csr)"
	@echo "  make istio-csr     5B: migrate to cert-manager istio-csr under traffic; istiod holds no CA key"
	@echo "  make demo-mesh     SPIFFE IDs, proxy-config secret, chain to our root, STRICT, gateway -> app identities"
	@echo
	@echo "Phase 6: crossing boundaries"
	@echo "  make flows         LB -> gateway mTLS (MUTUAL) + passthrough, out-of-mesh pod via gateway, mesh -> external (TLS origination)"
	@echo "  make demo-flows    the flows and their failures: missing/wrong client cert, client CA scope, PERMISSIVE, egress"
	@echo
	@echo "Phase 7: lifecycle and failure gallery"
	@echo "  make demo-lifecycle  renewals (ACME, cert-manager, Istio), revoke via step-ca + CRL, narrow the mesh anchor,"
	@echo "                       rotate Mesh CA G1 -> G2 -> G1 with traffic running (about 5 min; ROTATE_BACK=0 stays on G2)"
	@echo "  make demo-failures   expired, wrong SAN, missing intermediate, untrusted root, wrong EKU, clock skew, no client cert"
	@echo
	@echo "Phase 8: the talk (presentation/slidev)"
	@echo "  make slides        Presenter mode on http://localhost:3030 (npm ci on first use)"
	@echo "  make slides-build  Static build into presentation/slidev/dist"
	@echo "  make slides-check  Screenshot every slide at every click (Playwright) and report layout problems"
	@echo
	@echo "Keys: pki/<ca>/<ca>.key (gitignored), passphrases: secrets/ (gitignored)"

versions:
	@grep -E '^[A-Z_0-9]+_(VERSION|IMAGE|BRANCH) ' Makefile | sed 's/ *?= */ = /'

tools: bin/x509check

bin/x509check: tools/x509check/main.go
	@mkdir -p bin
	cd tools/x509check && GOTOOLCHAIN=local go build -o ../../bin/x509check .

ceremony: tools
	./scripts/ceremony.sh

show-pki:
	@for c in root edge kubernetes mesh internal; do \
	  f=pki/$$c/$$c.crt; [ -f $$f ] || { echo "$$c: missing"; continue; }; \
	  printf '%-11s %-30s %s\n' "$$c" "$$(openssl x509 -in $$f -noout -subject -nameopt multiline | awk -F'= ' '/commonName/{print $$2}')" "$$(openssl x509 -in $$f -noout -enddate)"; \
	  openssl x509 -in $$f -noout -ext basicConstraints,nameConstraints 2>/dev/null | grep -v X509v3 | sed 's/^ */            /'; \
	done

cluster: ceremony-auto
	K8S_NODE_IMAGE='$(K8S_NODE_IMAGE)' ./scripts/cluster.sh

ceremony-auto: tools
	AUTO=1 ./scripts/ceremony.sh >/dev/null || AUTO=1 ./scripts/ceremony.sh

demo-k8s-pki:
	./scripts/demo-k8s-pki.sh

cluster-delete:
	kind delete cluster --name $(CLUSTER) --kubeconfig $(KUBECONFIG)

EDGE_ENV = COREDNS_VERSION=$(COREDNS_VERSION) STEP_CA_VERSION=$(STEP_CA_VERSION) HAPROXY_BRANCH=$(HAPROXY_BRANCH) EDGE_CERT_DURATION=$(EDGE_CERT_DURATION)

tools-edge: bin/step bin/lego

bin/step:
	@mkdir -p build/dl bin
	curl -fsSL -o build/dl/step.tgz https://github.com/smallstep/cli/releases/download/v$(STEP_CLI_VERSION)/step_linux_$(STEP_CLI_VERSION)_amd64.tar.gz
	tar -xzf build/dl/step.tgz -C build/dl && cp build/dl/step_$(STEP_CLI_VERSION)/bin/step bin/step

bin/lego:
	@mkdir -p build/dl bin
	curl -fsSL -o build/dl/lego.tgz https://github.com/go-acme/lego/releases/download/$(LEGO_VERSION)/lego_$(LEGO_VERSION)_linux_amd64.tar.gz
	tar -xzf build/dl/lego.tgz -C build/dl lego && cp build/dl/lego bin/lego

edge: tools-edge
	$(EDGE_ENV) ./scripts/edge.sh

demo-edge:
	./scripts/demo-edge.sh

CM_ENV = CERT_MANAGER_VERSION=$(CERT_MANAGER_VERSION) TRUST_MANAGER_VERSION=$(TRUST_MANAGER_VERSION)

certmanager:
	$(CM_ENV) ./scripts/certmanager.sh

demo-certmanager:
	./scripts/demo-certmanager.sh

ISTIO_ENV = ISTIO_VERSION=$(ISTIO_VERSION) ISTIO_CSR_VERSION=$(ISTIO_CSR_VERSION)

tools-istio: bin/istioctl

bin/istioctl:
	@mkdir -p build/dl bin
	curl -fsSL -o build/dl/istioctl.tgz https://github.com/istio/istio/releases/download/$(ISTIO_VERSION)/istioctl-$(ISTIO_VERSION)-linux-amd64.tar.gz
	tar -xzf build/dl/istioctl.tgz -C build/dl istioctl && cp build/dl/istioctl bin/istioctl

istio: tools-istio
	MODE=plugin $(ISTIO_ENV) ./scripts/istio.sh

istio-csr: tools-istio
	MODE=csr $(ISTIO_ENV) ./scripts/istio.sh

demo-mesh:
	./scripts/demo-mesh.sh

flows:
	./scripts/flows.sh

demo-flows:
	./scripts/demo-flows.sh

demo-lifecycle:
	./scripts/demo-lifecycle.sh

demo-failures:
	./scripts/demo-failures.sh

vm-shell:
	multipass shell pki-lb

# Order: the edge first (it creates the VM, so the bridge IP is known), then the cluster binds the gateway to it
up: tools tools-edge tools-istio
	AUTO=1 ./scripts/ceremony.sh
	AUTO=1 $(EDGE_ENV) ./scripts/edge.sh
	AUTO=1 K8S_NODE_IMAGE='$(K8S_NODE_IMAGE)' ./scripts/cluster.sh
	AUTO=1 $(CM_ENV) ./scripts/certmanager.sh
	AUTO=1 MODE=plugin $(ISTIO_ENV) ./scripts/istio.sh
	AUTO=1 MODE=csr $(ISTIO_ENV) ./scripts/istio.sh
	AUTO=1 ./scripts/flows.sh

# down: stop everything, keep state (PKI, VM disk, step-ca DB). clean: also delete the VM and build/.
down: cluster-delete
	-docker rm -f pki-ca pki-dns
	-timeout 300 multipass stop pki-lb

clean: down
	-timeout 300 multipass delete --purge pki-lb
	-docker network rm pki-lab
	rm -rf ./build ./bin

clean-pki:
	@[ "$(CONFIRM)" = yes ] || { echo "This deletes every CA key. Run: make clean-pki CONFIRM=yes"; exit 1; }
	rm -rf ./pki ./secrets

# ---- Phase 8: the talk -------------------------------------------------------
SLIDES := presentation/slidev
$(SLIDES)/node_modules:
	cd $(SLIDES) && npm ci

slides: $(SLIDES)/node_modules
	cd $(SLIDES) && npx slidev --open

slides-build: $(SLIDES)/node_modules
	cd $(SLIDES) && npx slidev build

slides-check: $(SLIDES)/node_modules
	./scripts/slides-check.sh
