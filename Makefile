SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help init up down logs smoke test cluster install scale watch grafana uncluster preview tf-check connect-ci tunnel session

help:
	@echo 'make up          Start Docker Compose on http://127.0.0.1:8080'
	@echo 'make smoke       Check all three tiers on the local Compose stack'
	@echo 'make test        Run API tests against an isolated PostgreSQL container'
	@echo 'make down        Stop Compose, preserving the database'
	@echo 'make cluster     Start a local k3d cluster and install Relay on port 9080'
	@echo 'make scale       Measure HPA scale-out and recovery on k3d-relay'
	@echo 'make watch       Watch Kubernetes replica counts in a second terminal'
	@echo 'make uncluster   Delete the local relay cluster and its local database'
	@echo 'make tf-check    Validate Terraform and run AWS mock plans'
	@echo 'make preview     Rebuild the self-contained preview using the API Python dependencies'

init:
	@umask 077; if [[ ! -f .env ]]; then printf 'POSTGRES_PASSWORD=%s\n' "$$(openssl rand -hex 24)" > .env; fi

up: init
	docker compose up --build --wait --wait-timeout 150
	@echo 'Open http://127.0.0.1:8080'

down: init
	docker compose down

logs: init
	docker compose logs -f --tail 80

smoke:
	python3 scripts/smoke.py

test:
	bash scripts/test.sh

cluster:
	bash scripts/cluster.sh
	$(MAKE) install

install: init
	@test "$$(kubectl config current-context)" = k3d-relay || { echo 'Select k3d-relay first'; exit 1; }
	docker compose build
	@release="$$(openssl rand -hex 20)-0-1"; \
	set -e; \
	docker tag relay-api:local "relay-api:$$release"; \
	docker tag relay-web:local "relay-web:$$release"; \
	k3d image import "relay-api:$$release" "relay-web:$$release" --cluster relay; \
	BASE_URL=http://127.0.0.1:9080 bash scripts/install.sh "$$release"
	BASE_URL=http://127.0.0.1:9080 python3 scripts/smoke.py --read-only
	bash scripts/verify-monitoring.sh
	@echo 'Open http://127.0.0.1:9080'

scale:
	@test "$$(kubectl config current-context)" = k3d-relay || { echo 'Select k3d-relay first'; exit 1; }
	bash scripts/scale.sh

watch:
	kubectl --context k3d-relay -n relay get hpa api --watch

grafana:
	kubectl --context k3d-relay -n relay port-forward svc/grafana 3000:3000

uncluster:
	k3d cluster delete relay

preview:
	python3 scripts/preview.py

tf-check:
	terraform -chdir=infra fmt -recursive -check
	terraform -chdir=infra init -backend=false -lockfile=readonly
	terraform -chdir=infra validate
	terraform -chdir=infra test

connect-ci:
	bash scripts/aws.sh configure

tunnel:
	bash scripts/aws.sh tunnel

session:
	bash scripts/aws.sh session
