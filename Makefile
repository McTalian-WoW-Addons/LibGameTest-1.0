ROCKSBIN := $(HOME)/.luarocks/bin

.PHONY: test help

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | sed 's/:.*## /\t/'

test: ## Run the busted specs
	@$(ROCKSBIN)/busted

.DEFAULT_GOAL := help
