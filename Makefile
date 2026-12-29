# Every tool runs in a container. The host needs Docker, git, make and bash.
# `make check` runs every check of the repository; CI runs exactly that.

SHELL := /bin/bash
.DEFAULT_GOAL := help
# Targets share out/ and cache/, so never run them in parallel.
.NOTPARALLEL:

DOCKER ?= docker
# Foundry v1.11.0, pinned by the digest of its multi-platform image index.
FOUNDRY_IMAGE ?= ghcr.io/foundry-rs/foundry:v1.11.0@sha256:73cea6c040a2389ba81024b192450226be495638e390d3aa1a943c69b4d94610
# solc publishes official Linux builds of 0.8.24 for amd64 only; on an arm64
# host the image runs under emulation so that the compiler comes from
# binaries.soliditylang.org, the same binary CI uses.
DOCKER_PLATFORM ?= linux/amd64

# $(call foundry,NAME,COMMAND): run COMMAND in the Foundry image as the calling
# user, so that files written into the repository keep their owner. HOME is in
# .cache/ so that the solc download survives between runs.
foundry = $(DOCKER) run --rm --platform $(DOCKER_PLATFORM) \
	--name atveno-names-$(1)-$$$$ \
	--user "$$(id -u):$$(id -g)" -e HOME=/repo/.cache/home \
	-v "$(CURDIR)":/repo -w /repo \
	$(FOUNDRY_IMAGE) "$(2)"

# Local London chain. Anvil listens inside the container; Docker publishes it
# on the host's loopback only. Extra anvil flags go in ANVIL_ARGS.
ANVIL_PORT ?= 18545
ANVIL_CHAIN_ID ?= 31337
ANVIL_ARGS ?=
ANVIL_CONTAINER := atveno-names-anvil

.PHONY: help deps pins build test fmt fmt-check london-guard london-guard-test check clean anvil anvil-stop anvil-logs

help: ## List the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-18s %s\n", $$1, $$2}'

deps: ## Check out the pinned dependencies in lib/ (git submodules)
	git submodule update --init --depth 1

pins: ## Fail if a dependency, the image, solc or an action is not pinned
	$(call foundry,pins,tools/check-pins.sh)

build: ## Compile the contracts
	$(call foundry,build,forge build)

test: ## Run the Solidity tests
	$(call foundry,test,forge test -vvv)

fmt: ## Format the Solidity sources
	$(call foundry,fmt,forge fmt)

fmt-check: ## Fail if a Solidity source is not formatted
	$(call foundry,fmt-check,forge fmt --check)

london-guard: build ## Fail if built bytecode has an instruction London lacks
	$(call foundry,london-guard,tools/london-guard.sh out)

london-guard-test: build ## Test the London guard, including a non-London build
	$(call foundry,london-guard-test,tools/london-guard-test.sh)

check: deps pins fmt-check build test london-guard london-guard-test ## Run every check
	@echo "make check: all checks passed"

clean: ## Remove build output (keeps the solc download in .cache/)
	rm -rf out cache

anvil: ## Start a local London chain on 127.0.0.1:18545 in the background
	@if [ -n "$$($(DOCKER) ps -q --filter name=^/$(ANVIL_CONTAINER)$$)" ]; then \
		echo "$(ANVIL_CONTAINER) is already running on 127.0.0.1:$(ANVIL_PORT)"; exit 0; fi; \
	$(DOCKER) run -d --rm --platform $(DOCKER_PLATFORM) --name $(ANVIL_CONTAINER) \
		-p 127.0.0.1:$(ANVIL_PORT):8545 $(FOUNDRY_IMAGE) \
		"anvil --host 0.0.0.0 --port 8545 --hardfork london --chain-id $(ANVIL_CHAIN_ID) $(ANVIL_ARGS)" >/dev/null && \
	for i in $$(seq 1 60); do \
		if $(DOCKER) exec $(ANVIL_CONTAINER) cast chain-id --rpc-url http://127.0.0.1:8545 >/dev/null 2>&1; then \
			echo "anvil (London, chain id $(ANVIL_CHAIN_ID)) is listening on http://127.0.0.1:$(ANVIL_PORT)"; \
			echo "stop it with: make anvil-stop"; exit 0; fi; \
		sleep 0.5; \
	done; \
	echo "anvil did not answer within 30 s"; $(DOCKER) logs $(ANVIL_CONTAINER); exit 1

anvil-stop: ## Stop the local chain started by make anvil
	@if [ -n "$$($(DOCKER) ps -q --filter name=^/$(ANVIL_CONTAINER)$$)" ]; then \
		$(DOCKER) stop $(ANVIL_CONTAINER) >/dev/null && echo "stopped $(ANVIL_CONTAINER)"; \
	else echo "$(ANVIL_CONTAINER) is not running"; fi

anvil-logs: ## Follow the local chain's log
	$(DOCKER) logs -f $(ANVIL_CONTAINER)
