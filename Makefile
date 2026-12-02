.DEFAULT_GOAL := help
.PHONY: help up down restart ps logs traffic check smoke clean

help: ## Show available targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  %-10s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

up: ## Build and start the stack
	docker compose up -d --build --wait

down: ## Stop the stack and keep its data
	docker compose down

restart: down up ## Restart the stack

ps: ## Show container status
	docker compose ps

logs: ## Follow logs from all containers
	docker compose logs -f

traffic: ## Send test traffic through HAProxy (DURATION=60)
	./scripts/traffic.sh $(or $(DURATION),60)

check: ## Validate the HAProxy, Prometheus, Alloy and Compose configs
	docker compose config --quiet
	docker compose run --rm --no-deps haproxy haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg
	docker compose run --rm --no-deps --entrypoint promtool prometheus check config /etc/prometheus/prometheus.yml
	docker compose run --rm --no-deps alloy fmt /etc/alloy/config.alloy | diff -u alloy/config.alloy -

smoke: ## Test a running stack end to end
	./scripts/smoke-test.sh

clean: ## Stop the stack and delete its data volumes
	docker compose down -v
