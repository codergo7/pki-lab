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

CLUSTER    ?= pki-lab
DOMAIN     ?= pki.lab
export KUBECONFIG := $(CURDIR)/.kube/config
export PATH := $(CURDIR)/bin:$(PATH)

.PHONY: help tools up down clean clean-pki ceremony show-pki versions cluster cluster-delete demo-k8s-pki ceremony-auto

help:
	@echo "PKI lab targets"
	@echo "  make up            Build everything that exists so far (ceremony + cluster)"
	@echo "  make down          Delete the lab cluster, keep the PKI"
	@echo "  make clean         Remove built tools in bin/, keep keys and certificates"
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

up: tools
	AUTO=1 ./scripts/ceremony.sh
	AUTO=1 K8S_NODE_IMAGE='$(K8S_NODE_IMAGE)' ./scripts/cluster.sh

down: cluster-delete

clean:
	rm -f bin/x509check

clean-pki:
	@[ "$(CONFIRM)" = yes ] || { echo "This deletes every CA key. Run: make clean-pki CONFIRM=yes"; exit 1; }
	rm -rf ./pki ./secrets
