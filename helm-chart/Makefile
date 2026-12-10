# go-sse Helm chart Makefile (requires Helm 4).
# Works with GNU Make 3.81+ (macOS default). Run `make help` to list the targets.

HELM_VERSION    := 4.3.3
HELM_IMAGE      := alpine/helm:$(HELM_VERSION)
HELM_DOCS_IMAGE := jnorwood/helm-docs:v1.15.1
## Release name used by template, dry-run, install and uninstall
RELEASE         ?= go-sse
## Namespace used by template, dry-run, install and uninstall
NAMESPACE       ?= go-sse

SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

.PHONY: help check-deps install-deps check-helm check-version test helm lint template dry-run install uninstall package gen-docs sync-dashboard

##@ General

# Self-documented help. To show a new target in the help, add a comment
# starting with "##" on the line of the target ("target: ## Description").
# "##@ Name" starts a new section. Variables that can be overridden from the
# command line are documented with a "## Description" line just above the
# "VAR ?= value" line (a comment on the same line would add spaces to the
# value). Plain explanations use a single "#".
help: ## Show this help
	@awk 'BEGIN { FS = ":.*## " } \
		/^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5); next } \
		/^[a-zA-Z0-9_.-]+:.*## / { printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@awk '/^## / { desc = substr($$0, 4); next } \
		/^[A-Z_][A-Z0-9_]* *[?]=/ && desc != "" { n = split($$0, kv, / *[?]= */); def = (n > 1 && kv[2] != "") ? kv[2] : "empty"; \
			if (def ~ /[$$][(](shell|if) /) def = "computed, see the Makefile"; \
			if (!found++) printf "\n\033[1mVariables (override with make TARGET VAR=value)\033[0m\n"; \
			printf "  \033[36m%-16s\033[0m %s (default: %s)\n", kv[1], desc, def } \
		{ desc = "" }' $(MAKEFILE_LIST)
	@printf "\nUsage: make \033[36mTARGET\033[0m [VAR=value]\n"

check-deps: ## Check that all required software is installed
	@../scripts/check-deps.sh

install-deps: ## Install required software (except Docker) with apt/xcode + mise
	@../scripts/install-deps.sh

# Fails unless the local helm binary is Helm 4 (Helm 3 is not supported).
check-helm:
	@v=$$(helm version --template '{{.Version}}' 2>/dev/null || true); \
	case "$$v" in \
	  v4.*) ;; \
	  *) echo "[ERROR] Helm 4 is required (found: '$${v:-none}'). Run: make install-deps"; exit 1 ;; \
	esac

# Runs Helm 4 in a container (no local install needed): make helm CMD="version"
helm:
	docker run --rm --name helm-exec \
		--user $$(id -u):$$(id -g) \
		--mount type=bind,src="$$(pwd)",dst=/helm-chart \
		-w /helm-chart \
		-e HELM_CACHE_HOME=/helm-chart/.helm/cache \
		-e HELM_CONFIG_HOME=/helm-chart/.helm/config \
		-e HELM_DATA_HOME=/helm-chart/.helm/data \
		$(HELM_IMAGE) \
		$(CMD)

##@ Chart

lint: check-version ## Lint the chart (Helm 4 in Docker) and check appVersion against ../VERSION
	$(MAKE) helm CMD="lint --strict ."

check-version: ## Check that appVersion matches ../VERSION and image.tag is empty
	@../scripts/version.sh check

# The rendered image must be "<repository>:<VERSION>" (image.tag defaults to appVersion).
test: check-version ## Render the chart (Helm 4 in Docker) and check the image tag against ../VERSION
	@version="$$(../scripts/version.sh get)"; \
	image="$$($(MAKE) --no-print-directory helm CMD="template $(RELEASE) . --namespace $(NAMESPACE)" | awk '$$1 == "image:" { gsub(/"/, "", $$2); print $$2; exit }')"; \
	if [ "$$image" != "aeciopires/go-sse:$$version" ]; then \
	  echo "[ERROR] rendered image is '$$image', expected 'aeciopires/go-sse:$$version'"; exit 1; \
	fi; \
	echo "[OK] rendered image: $$image"

template: ## Render the manifests locally (Helm 4 in Docker)
	$(MAKE) helm CMD="template $(RELEASE) . --namespace $(NAMESPACE)"

package: ## Package the chart into ./packages (Helm 4 in Docker)
	$(MAKE) helm CMD="package . -d packages"

gen-docs: ## Regenerate README.md from README.md.gotmpl and values.yaml
	docker run --rm --name helm-docs \
		--user $$(id -u):$$(id -g) \
		--mount type=bind,src="$$(pwd)",dst=/helm-chart \
		-w /helm-chart \
		$(HELM_DOCS_IMAGE) \
		helm-docs

sync-dashboard: ## Copy the Grafana dashboard from ../app/dashboard
	cp ../app/dashboard/go-sse-dashboard.json dashboards/go-sse-dashboard.json

##@ Current cluster

dry-run: check-helm ## Simulate the install against the current cluster
	helm upgrade --install $(RELEASE) . \
		--namespace $(NAMESPACE) \
		--create-namespace \
		--dry-run=server \
		--debug

install: check-helm ## Install/upgrade the chart in the current cluster
	helm upgrade --install $(RELEASE) . \
		--namespace $(NAMESPACE) \
		--create-namespace \
		--wait

uninstall: check-helm ## Uninstall the chart
	helm uninstall $(RELEASE) \
		--namespace $(NAMESPACE)
