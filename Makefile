# Atalhos para operar a stack. Rode `make` para ver a lista.
SHELL := /bin/bash
.DEFAULT_GOAL := help

COMPOSE      := docker compose
DEMO_COMPOSE := docker compose -p printer-monitoring-demo -f docker-compose.yml -f demo/docker-compose.demo.yml
# Imagens usadas pela validação: as mesmas versões do docker-compose.yml.
image = $(shell grep -m1 -oE 'image: $(1):[^ ]+' docker-compose.yml | cut -d' ' -f2)
PROMETHEUS_IMAGE   := $(call image,prom/prometheus)
ALERTMANAGER_IMAGE := $(call image,prom/alertmanager)
BLACKBOX_IMAGE     := $(call image,prom/blackbox-exporter)
SNMP_IMAGE         := $(call image,prom/snmp-exporter)
RUN := docker run --rm -u "$$(id -u):$$(id -g)" -v "$(CURDIR):/repo:ro" -w /repo
# Sem inventário próprio, a validação usa o da demo.
INVENTORY := $(if $(wildcard prometheus/targets/*.yml),prometheus/targets,demo/targets)

.PHONY: help init up down restart ps logs reload validate test check probe snmp-test demo demo-down

help: ## Mostra esta ajuda
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

init: .env prometheus/targets/printers.yml ## Cria o .env (senha aleatória) e o inventário inicial
	@echo "Pronto. Cadastre as impressoras em prometheus/targets/printers.yml e rode: make up"

.env:
	@sed "s|^GRAFANA_ADMIN_PASSWORD=.*|GRAFANA_ADMIN_PASSWORD=$$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)|" .env.example > .env
	@chmod 600 .env
	@echo "Criado .env com senha aleatória para o Grafana (usuário admin): veja GRAFANA_ADMIN_PASSWORD no .env"

prometheus/targets/printers.yml:
	@cp prometheus/printers.example.yml $@
	@echo "Criado $@ a partir do exemplo"

up: .env ## Sobe (ou atualiza) a stack
	$(COMPOSE) up -d --remove-orphans

down: ## Para a stack (os dados são mantidos)
	$(COMPOSE) down

restart: ## Reinicia todos os serviços
	$(COMPOSE) restart

ps: ## Estado dos serviços
	$(COMPOSE) ps

logs: ## Acompanha os logs (ex.: make logs S=prometheus)
	$(COMPOSE) logs -f --tail=100 $(S)

reload: ## Recarrega as configurações sem reiniciar
	$(COMPOSE) kill -s HUP prometheus alertmanager blackbox-exporter snmp-exporter

validate: ## Valida todas as configurações (não precisa da stack no ar)
	@test -f .env || export GRAFANA_ADMIN_PASSWORD=x; $(COMPOSE) config --quiet && echo "docker-compose.yml OK"
	docker run --rm -v "$(CURDIR)/prometheus:/etc/prometheus:ro" -v "$(CURDIR)/$(INVENTORY):/etc/prometheus/targets:ro" \
	  --entrypoint promtool $(PROMETHEUS_IMAGE) check config /etc/prometheus/prometheus.yml
	$(RUN) --entrypoint promtool $(PROMETHEUS_IMAGE) check rules prometheus/rules/printers.yml prometheus/rules/monitoring.yml
	$(RUN) -w /repo/alertmanager --entrypoint amtool $(ALERTMANAGER_IMAGE) check-config alertmanager.yml
	$(RUN) $(BLACKBOX_IMAGE) --config.file=blackbox/blackbox.yml --config.check
	$(RUN) $(SNMP_IMAGE) --config.file=snmp-exporter/snmp.yml --config.file=snmp-exporter/auths.yml --dry-run
	@python3 -m json.tool grafana/dashboards/printers-overview.json >/dev/null && echo "Dashboard OK"

test: ## Roda os testes unitários das regras de alerta
	$(RUN) -w /repo/prometheus/tests --entrypoint promtool $(PROMETHEUS_IMAGE) test rules printers.test.yml

check: validate test ## validate + test

probe: ## Testa ping e web de uma impressora (make probe IP=192.168.0.50)
	@test -n "$(IP)" || { echo "Uso: make probe IP=<endereço>"; exit 1; }
	$(COMPOSE) exec prometheus wget -qO- 'http://blackbox-exporter:9115/probe?module=icmp&target=$(IP)&debug=true'
	$(COMPOSE) exec prometheus wget -qO- 'http://blackbox-exporter:9115/probe?module=http_printer&target=http://$(IP)/&debug=true'

snmp-test: ## Consulta SNMP de uma impressora (make snmp-test IP=192.168.0.50 [AUTH=public_v1])
	@test -n "$(IP)" || { echo "Uso: make snmp-test IP=<endereço> [AUTH=public_v2]"; exit 1; }
	$(COMPOSE) exec prometheus wget -qO- 'http://snmp-exporter:9116/snmp?target=$(IP)&module=printer&auth=$(or $(AUTH),public_v2)'

demo: .env ## Sobe a demonstração com impressoras simuladas
	$(DEMO_COMPOSE) up -d --build --remove-orphans
	@echo "Demo no ar: http://localhost:3000 (usuário admin, senha no .env). Alertas aparecem após ~5 min."

demo-down: ## Derruba a demonstração e apaga os dados dela
	$(DEMO_COMPOSE) down -v --remove-orphans
