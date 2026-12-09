SHELL := /bin/zsh
.DEFAULT_GOAL := help

BACKEND_DIR := backend
FRONTEND_DIR := frontend
RELAY_DIR := relay
PYTHON ?= python3
VENV := $(BACKEND_DIR)/.venv
CAMERA_RIG := tools/camera-rig/docker-compose.yml
PIP := $(VENV)/bin/pip
MANAGE := $(VENV)/bin/python $(BACKEND_DIR)/manage.py
FLUTTER ?= flutter
# Postgres for `backend-test-pg`. The suite's Postgres-only guards skip on
# sqlite, so a run that must prove something has to pin the engine.
TEST_DATABASE_URL ?= postgres://postgres:postgres@127.0.0.1:5432/pointy
GO ?= go
GO_CACHE ?= $(RELAY_DIR)/.gocache
GO_MOD_CACHE ?= $(RELAY_DIR)/.gomodcache
OPS_DIR ?= ops
WEB_HOST ?= 127.0.0.1
WEB_PORT ?= 8080
API_HOST ?= 127.0.0.1
API_PORT ?= 8000
RELAY_HTTP_ADDR ?= 127.0.0.1:8091
RELAY_ADMIN_HTTP_ADDR ?=
RELAY_CONNECTOR_ADDR ?= 127.0.0.1:8092
RELAY_CONTROL_URL ?= http://$(RELAY_HTTP_ADDR)
RELAY_ALLOW_INSECURE_CONTROL ?= true
RELAY_CONTROL_CA ?=
RELAY_CONTROL_CLIENT_CERT ?=
RELAY_CONTROL_CLIENT_KEY ?=
RELAY_CONTROL_TLS_SERVER_NAME ?=
RELAY_DATABASE_URL ?= postgres://postgres:postgres@127.0.0.1:5432/pointy?sslmode=disable
RELAY_REDIS_URL ?= redis://127.0.0.1:6379/0
RELAY_E2E_DATABASE_URL ?= $(RELAY_DATABASE_URL)
RELAY_E2E_REDIS_URL ?= $(RELAY_REDIS_URL)
RELAY_NODE_ID ?=
RELAY_NODE_INTERNAL_URL ?=
RELAY_NODE_PROXY_TOKEN ?=
RELAY_DRAINING ?= false
RELAY_ALLOW_INSECURE_NODE_PROXY ?= false
RELAY_TICKET_TTL ?= 15m
RELAY_TICKET_REFRESH_TTL ?= 168h
RELAY_STREAM_OPEN_TIMEOUT ?= 5s
RELAY_REQUEST_TIMEOUT ?= 60s
RELAY_MAX_REQUEST_BODY_BYTES ?= 10485760
RELAY_MAX_RESPONSE_BODY_BYTES ?= 52428800
RELAY_MAX_CONCURRENT_REQUESTS ?= 512
RELAY_RATE_LIMIT_WINDOW ?= 1m
RELAY_RATE_LIMIT_RELAY_REQUESTS ?= 600
RELAY_RATE_LIMIT_TICKET_ISSUE ?= 60
RELAY_RATE_LIMIT_TICKET_REFRESH ?= 120
RELAY_ALLOW_INSECURE_HTTP ?= true
RELAY_ALLOW_INSECURE_CONNECTOR ?= true
RELAY_HTTP_TLS_CERT ?=
RELAY_HTTP_TLS_KEY ?=
RELAY_HTTP_TLS_SERVER_NAME ?=
RELAY_HTTP_CLIENT_CA ?=
RELAY_REQUIRE_ADMIN_CLIENT_CERT ?= false
RELAY_PRODUCTION ?= false
RELAY_CONNECTOR_TLS_CERT ?=
RELAY_CONNECTOR_TLS_KEY ?=
RELAY_CONNECTOR_TLS_SERVER_NAME ?=
RELAY_CONNECTOR_CLIENT_CA ?=
RELAY_CONNECTOR_CLIENT_CA_KEY ?=
RELAY_CONNECTOR_CLIENT_CERT_TTL ?= 2160h
RELAY_AUTO_TLS ?= true
RELAY_GENERATED_TLS_CA_TTL ?= 87600h
RELAY_GENERATED_TLS_SERVER_CERT_TTL ?= 9528h
RELAY_GENERATED_TLS_ROTATION_WINDOW ?= 720h
RELAY_TLS_CA ?=
RELAY_TLS_CERT ?=
RELAY_TLS_KEY ?=
RELAY_TLS_SERVER_NAME ?=
RELAY_ADMIN_TOKEN ?=
# fulus.ly exchange rates. TWO secrets, opposite directions: TOKEN is the bearer
# on our OUTBOUND polling requests; WEBHOOK_SECRET verifies rates fulus pushes
# INBOUND. Both empty by default — rates stay off until they are set.
RELAY_FULUS_TOKEN ?=
RELAY_FULUS_BASE_URL ?= https://fulus.ly/api/v1
RELAY_FULUS_WEBHOOK_SECRET ?=
RELAY_FULUS_POLL_INTERVAL ?= 30m
RELAY_CONNECTOR_TOKEN ?=
RELAY_CONNECTOR_SETUP_TOKEN ?=
RELAY_CONNECTOR_CONFIG_URL ?=
RELAY_CONNECTOR_STATE_FILE ?=
RELAY_BACKEND_URL ?= http://127.0.0.1:8000
RELAY_CONNECTOR_REQUEST_TIMEOUT ?= 30s
RELAY_CONNECTOR_MAX_CONCURRENT_REQUESTS ?= 64
RELAY_CONNECTOR_CLIENT_CERT_ROTATION_WINDOW ?= 336h
RELAY_SUBSCRIPTION_INSTALLATION_ID ?=
RELAY_SUBSCRIPTION_ACTOR ?=
RELAY_SUBSCRIPTION_REASON ?=
RELAY_SUBSCRIPTION_RELAY_ENABLED ?=
RELAY_SUBSCRIPTION_ACTIVE ?=
RELAY_SUBSCRIPTION_AI_ENABLED ?=
RELAY_SUBSCRIPTION_ENDS_AT ?=
RELAY_SUBSCRIPTION_CLEAR_END ?= false
# Remote-relay dev flavor (make dev-remote): point the LOCAL backend + connector at
# the hosted relay instead of running one locally — mirrors the on-prem topology.
# The connector setup token is auto-generated each run; no manual steps needed.
# The backend self-enrolls on first run using POINTY_RELAY_ENROLLMENT_TOKEN from
# backend/.env; subsequent runs reuse the stored installation from the local DB.
# To mint a fresh enrollment token: make relay-remote-provision ... (operator only).
RELAY_REMOTE_HOST ?= my.dftr.ly
RELAY_REMOTE_ADMIN_TOKEN ?=
RELAY_REMOTE_SHOP_NAME ?= Dev Remote Shop
RELAY_REMOTE_BUSINESS_ID ?= dev-remote
# Connector dial target: the Jelastic L4 TCP endpoint that forwards to the relay's
# 8092 connector listener (the HTTPS names only carry HTTP/443 via the SLB).
# tunnel.dftr.ly is a CNAME to node11166-env-9493505…, so a recreated endpoint
# is a DNS edit; the port is still the platform's.
RELAY_REMOTE_CONNECTOR_DIAL ?= tunnel.dftr.ly:11061
RELAY_REMOTE_CONNECTOR_STATE_FILE ?= $(abspath $(RELAY_DIR)/.connector-state-remote.json)
RELAY_REMOTE_TOKEN_FILE ?= $(abspath $(RELAY_DIR)/.remote-setup-token)
POSTGRES_HOST ?= 127.0.0.1
POSTGRES_PORT ?= 5432
LOAD_BASE_URL ?= http://127.0.0.1:8000/api
LOAD_DURATION ?= 60
LOAD_WORKERS ?= 4
LOAD_EXTRA ?=
STRESS_DURATION ?= 1800
STRESS_WORKERS ?= 16384
STRESS_START_WORKERS ?= 8
STRESS_STEP_WORKERS ?= 128
STRESS_STEP_DURATION ?= 180
STRESS_COLLAPSE_FAILURE_RATE ?= 0.01
STRESS_COLLAPSE_P95_MS ?= 2000
ENDURANCE_DURATION ?= 3600
ENDURANCE_WORKERS ?= 4

.PHONY: help setup install docker-check postgres postgres-stop postgres-logs postgres-ping redis redis-local redis-stop redis-logs redis-ping \
	backend-venv backend-install backend-env backend-migrate backend-migrations backend-dev-migrate backend-run backend-run-remote \
	backend-load-test backend-stress-test backend-endurance-test \
	backend-tracked-simulation backend-stock-integrity backend-contract-gate backend-search-eval \
	backend-shell backend-superuser backend-test backend-test-pg backend-test-keepdb backend-test-slowest \
	backend-check backend-celery backend-celery-beat backend-ftp backend-ingest-footage \
	frontend-install frontend-l10n frontend-run frontend-web frontend-web-build frontend-test frontend-camera-wedge-test frontend-camera-wedge-linux frontend-camera-wedge-linux-clean frontend-camera-wedge-preview frontend-calculator-preview frontend-e2e frontend-analyze frontend-format frontend-navigation-preview frontend-balances-preview frontend-employee-loans-preview frontend-scales-preview frontend-invoice-attribution-preview frontend-learning-preview frontend-integrations-preview frontend-moamalat-preview frontend-bulk-price-preview frontend-bulk-tracking-preview frontend-reorder-preview frontend-recharge-preview frontend-portal-payments-preview frontend-printers-preview frontend-reports-preview frontend-marketing-preview frontend-app-update-preview frontend-remote-sessions-preview \
	marketing-site marketing-site-capture marketing-site-dist marketing-pos-tour \
	camera-rig camera-rig-stop camera-rig-logs camera-rig-test \
	relay-install relay-airalo-fake relay-format relay-check relay-test relay-production-test relay-fleet-test relay-run relay-openserp relay-openserp-stop relay-connector relay-connector-remote relay-migrate relay-provision relay-subscription-update relay-remote-mint relay-remote-activate relay-remote-provision relay-cli \
	onprem-test onprem-keeper-revision onprem-rehearsal onprem-rehearsal-clean onprem-move-test upgrade-rehearsal upgrade-check android-release-key \
	format check test e2e dev dev-local dev-no-redis dev-ai dev-remote ai-enable ai-enable-remote postgres-ready clean

help: ## Show available commands.
	@awk 'BEGIN {FS = ":.*##"; printf "\nPointy POS commands\n\n"} /^[a-zA-Z0-9_-]+:.*##/ {printf "  %-22s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

setup: backend-env backend-install frontend-install relay-install ## Prepare backend, frontend, and relay dependencies.

install: setup ## Alias for setup.

docker-check: ## Check that Docker is reachable.
	@docker info >/dev/null 2>&1 || { \
		printf "\nDocker is not reachable.\n"; \
		printf "Open Docker Desktop, then retry this command.\n"; \
		printf "If you have redis-server installed locally, use: make dev-local\n\n"; \
		exit 1; \
	}

postgres: docker-check ## Start PostgreSQL in the background with Docker Compose.
	docker compose up -d postgres

postgres-stop: ## Stop PostgreSQL.
	docker compose stop postgres

postgres-logs: ## Tail PostgreSQL logs.
	docker compose logs -f postgres

postgres-ping: ## Check PostgreSQL connectivity.
	@command -v pg_isready >/dev/null 2>&1 || { \
		printf "\npg_isready was not found on PATH.\n"; \
		exit 1; \
	}
	pg_isready -h "$(POSTGRES_HOST)" -p "$(POSTGRES_PORT)"

redis: docker-check ## Start Redis in the background with Docker Compose.
	docker compose up -d redis

redis-local: ## Run Redis locally without Docker.
	@command -v redis-server >/dev/null 2>&1 || { \
		printf "\nredis-server was not found on PATH.\n"; \
		printf "Install Redis locally, or open Docker Desktop and use: make redis\n\n"; \
		exit 1; \
	}
	redis-server --port 6379

redis-stop: ## Stop Redis.
	docker compose stop redis

redis-logs: ## Tail Redis logs.
	docker compose logs -f redis

redis-ping: ## Check Redis connectivity on localhost:6379.
	@command -v redis-cli >/dev/null 2>&1 || { \
		printf "\nredis-cli was not found on PATH.\n"; \
		exit 1; \
	}
	redis-cli -h 127.0.0.1 -p 6379 ping

backend-venv: ## Create the backend virtual environment.
	@test -d "$(VENV)" || $(PYTHON) -m venv "$(VENV)"

$(VENV)/.installed: $(BACKEND_DIR)/pyproject.toml | backend-venv
	$(PIP) install -e "$(BACKEND_DIR)"
	@touch "$@"

backend-install: $(VENV)/.installed ## Install backend dependencies into backend/.venv.

backend-env: ## Create backend/.env from the example when missing.
	@test -f "$(BACKEND_DIR)/.env" || cp "$(BACKEND_DIR)/.env.example" "$(BACKEND_DIR)/.env"

backend-migrate: backend-env backend-install ## Apply Django migrations.
	$(MANAGE) migrate

backend-migrations: backend-env backend-install ## Generate Django migrations.
	$(MANAGE) makemigrations

backend-dev-migrate: backend-env backend-install
	$(MANAGE) makemigrations
	$(MANAGE) migrate

backend-run: backend-env backend-install ## Run the Django API server.
	POINTY_DISCOVERY_API_PORT="$(API_PORT)" $(MANAGE) runserver $(API_HOST):$(API_PORT)

backend-run-remote: backend-env backend-install ## Run Django against the remote relay (used by dev-remote; self-enrolls on first run).
	POINTY_RELAY_CONTROL_URL="https://$(RELAY_REMOTE_HOST)" \
		POINTY_RELAY_PUBLIC_API_URL="https://$(RELAY_REMOTE_HOST)" \
		POINTY_RELAY_CONNECTOR_ADDR="$(RELAY_REMOTE_CONNECTOR_DIAL)" \
		POINTY_RELAY_CONNECTOR_TLS_SERVER_NAME="$(RELAY_REMOTE_HOST)" \
		POINTY_RELAY_ALLOW_INSECURE_CONTROL=false \
		POINTY_RELAY_CONNECTOR_SETUP_TOKEN="$$(cat '$(RELAY_REMOTE_TOKEN_FILE)')" \
		POINTY_DISCOVERY_API_PORT="$(API_PORT)" \
		$(MANAGE) runserver $(API_HOST):$(API_PORT)

backend-shell: backend-env backend-install ## Open the Django shell.
	$(MANAGE) shell

backend-superuser: backend-env backend-install ## Create a Django superuser.
	$(MANAGE) createsuperuser

backend-load-test: backend-env backend-install ## Run opt-in checkout load test against a running API server.
	$(MANAGE) checkout_load --base-url "$(LOAD_BASE_URL)" --duration "$(LOAD_DURATION)" --workers "$(LOAD_WORKERS)" $(LOAD_EXTRA)

backend-stress-test: backend-env backend-install ## Run an automatic ramping checkout stress test against a running API server.
	$(MANAGE) checkout_load --ramp \
		--base-url "$(LOAD_BASE_URL)" \
		--duration "$(STRESS_DURATION)" \
		--start-workers "$(STRESS_START_WORKERS)" \
		--max-workers "$(STRESS_WORKERS)" \
		--step-workers "$(STRESS_STEP_WORKERS)" \
		--step-duration "$(STRESS_STEP_DURATION)" \
		--collapse-failure-rate "$(STRESS_COLLAPSE_FAILURE_RATE)" \
		--collapse-p95-ms "$(STRESS_COLLAPSE_P95_MS)" \
		$(LOAD_EXTRA)

# The identified-stock oracle, driven long enough to find what a hundred
# operations do not. A failure prints the operation and the disagreement, and
# SIM_SEED reproduces it exactly.
SIM_SEED ?= 1
SIM_OPERATIONS ?= 500
backend-tracked-simulation: backend-env backend-install ## Run the identified-stock oracle (SIM_SEED, SIM_OPERATIONS).
	$(MANAGE) simulate_tracked_stock --seed "$(SIM_SEED)" --operations "$(SIM_OPERATIONS)"

# Read-only, and safe on a live shop: the fourteen §5.4 invariants over real
# data. Exits non-zero when one does not hold, so it can go on a schedule.
backend-stock-integrity: backend-env backend-install ## Check the identified-stock invariants against the database.
	$(MANAGE) check_stock_integrity

# Read-only, and the gate on any **contract** migration — one that removes
# something the previous release still writes. It asks the relay whether every
# installation is past a given version. Exit 0 means the removal is safe;
# anything else names what is holding it shut.
CONTRACT_FLOOR ?=
backend-contract-gate: backend-env backend-install ## Is the whole fleet past a version? (CONTRACT_FLOOR=x.y.z)
	@test -n "$(CONTRACT_FLOOR)" || { echo "set CONTRACT_FLOOR=<the version the removal is safe past>"; exit 2; }
	$(MANAGE) check_fleet_minimum_version --floor "$(CONTRACT_FLOOR)"

backend-endurance-test: backend-env backend-install ## Run a long checkout endurance test against a running API server.
	$(MANAGE) checkout_load --base-url "$(LOAD_BASE_URL)" --duration "$(ENDURANCE_DURATION)" --workers "$(ENDURANCE_WORKERS)" $(LOAD_EXTRA)

backend-test: backend-env backend-install ## Run backend tests.
	$(MANAGE) test apps

backend-test-pg: backend-env backend-install postgres ## Run backend tests, refusing to fall back to sqlite.
	DATABASE_URL="$(TEST_DATABASE_URL)" POINTY_REQUIRE_POSTGRES=1 $(MANAGE) test apps

# The inner dev loop. --keepdb skips creating the database and replaying every
# migration, which on Postgres is most of the wall clock of a short run.
#
# The catch is the one this repo cares about: a kept database is only as correct
# as the last time it was built. Django applies *new* migrations to it, but a
# migration edited in place, or reverted, leaves a schema that no longer matches
# the tree — and the run goes green anyway. So this is deliberately not what
# `backend-test` does. Reach for it while iterating; prove it with `make
# backend-test-pg`, which builds the database from nothing every time.
#
#   make backend-test-keepdb TEST_LABELS=apps.surveillance
TEST_LABELS ?= apps
backend-test-keepdb: backend-env backend-install ## Run backend tests reusing the existing test database (fast, see notes).
	$(MANAGE) test --keepdb $(TEST_LABELS)

# Which tests are actually costing the time. Django prints the slowest N after
# the run; anything an order of magnitude above its neighbours is usually a real
# sleep or an expensive fixture rather than the work under test.
TEST_DURATIONS ?= 15
backend-test-slowest: backend-env backend-install ## Run backend tests and print the slowest ones.
	$(MANAGE) test --durations=$(TEST_DURATIONS) $(TEST_LABELS)

backend-check: backend-env backend-install ## Run Django system checks.
	$(MANAGE) check

# Product search relevance on whatever catalogue DATABASE_URL points at (best: a
# copy of a shop's data). Recorded field misses + SEARCH_EVAL_SYNTHETIC generated
# ones; reports how often the meant product is in the top 1/5/10 and on page one.
SEARCH_EVAL_SYNTHETIC ?= 200
backend-search-eval: backend-env backend-install ## Measure whether product search finds what people meant.
	$(MANAGE) search_eval --synthetic $(SEARCH_EVAL_SYNTHETIC)

backend-celery: backend-env backend-install ## Run a Celery worker.
	cd "$(BACKEND_DIR)" && .venv/bin/celery -A pointy worker -l info

backend-celery-beat: backend-env backend-install ## Run the Celery Beat scheduler.
	cd "$(BACKEND_DIR)" && .venv/bin/celery -A pointy beat -l info

backend-ftp: backend-env backend-install ## Run the FTP server DVRs upload footage to, with its ingest (port 2121).
	$(MANAGE) run_ftp_server

backend-ingest-footage: backend-env backend-install ## Decide due FTP uploads now and tidy the footage archive.
	$(MANAGE) ingest_footage --housekeeping

frontend-install: ## Install Flutter dependencies.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) pub get

frontend-l10n: frontend-install ## Generate Flutter localization files.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) gen-l10n

frontend-run: frontend-install ## Run the Flutter app on the default selected device.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run

frontend-web: frontend-install ## Run the Flutter app as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT)

frontend-web-build: frontend-install ## Build the web app the relay serves on app.dftr.ly (frontend/build/web), as the app-web image does: WebAssembly + JS, fingerprinted, preloaded, precompressed (needs brotli).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) build web --wasm --release --dart-define=POINTY_RELAY_HOSTED_WEB=true
	cd "$(FRONTEND_DIR)" && ../tools/flutter_web_postbuild.sh

CARDS_DIR ?= cards
.PHONY: cards-install cards-check cards-run cards-web cards-web-build cards-preview cards-preview-live cards-temp-mail-preview cards-splash cards-bundle-art cards-bundle-shelf catalog-bnplus-limits
CARDS_WEB_PORT ?= 8090
CARDS_WEB_APP_PORT ?= 8093

cards-install: ## Fetch the «دفتر كروت» card app's packages.
	cd "$(CARDS_DIR)" && $(FLUTTER) pub get

cards-check: cards-install ## Analyze and test the card app and the shared brand package.
	cd shared/pointy_brand && $(FLUTTER) pub get && $(FLUTTER) analyze && $(FLUTTER) test
	cd "$(CARDS_DIR)" && $(FLUTTER) gen-l10n && $(FLUTTER) analyze && $(FLUTTER) test

cards-run: cards-install ## Run the card app (CARDS_RELAY_URL / CARDS_CHANNEL pick the relay and the build's channel).
	cd "$(CARDS_DIR)" && $(FLUTTER) run --dart-define=CARDS_RELAY_URL=$(or $(CARDS_RELAY_URL),http://127.0.0.1:8091) --dart-define=CARDS_CHANNEL=$(CARDS_CHANNEL)

cards-web: cards-install ## Run the card app's web build on :8093 against a local relay (make relay-run allows that origin).
	cd "$(CARDS_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(CARDS_WEB_APP_PORT) --dart-define=CARDS_RELAY_URL=$(or $(CARDS_RELAY_URL),http://127.0.0.1:8091) --dart-define=CARDS_CHANNEL=web

cards-web-build: cards-install ## Build the web app for cards.dftr.ly (cards/build/web), as the cards-web image does: fingerprinted, preloaded, precompressed (needs brotli).
	cd "$(CARDS_DIR)" && $(FLUTTER) build web --wasm --release --dart-define=CARDS_RELAY_URL=$(or $(CARDS_RELAY_URL),https://my.dftr.ly) --dart-define=CARDS_CHANNEL=web
	cd "$(CARDS_DIR)" && ../tools/flutter_web_postbuild.sh

cards-preview: cards-install ## Run the card app's preview harness (?screen=board|on :8088 (/?screen=walk|home|home-live|notice|welcome|waiting|inbox|message|link|ended|busy|web, &theme=dark)|my-cards|account|brand) as a local web server.
	cd "$(CARDS_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(CARDS_WEB_PORT) -t lib/dev/cards_preview.dart

cards-temp-mail-preview: cards-install ## «بريد مؤقت» on the real app with an in-memory mail.tm, on :8088 (/?screen=walk|home|home-box|home-live|notice|welcome|waiting|inbox|message|link|ended|busy|web, &theme=dark, &duo=1 for the iPhone Duo).
	cd "$(CARDS_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port 8088 -t lib/dev/temp_mail_preview.dart

cards-preview-live: cards-install ## The preview harness signed in on a local relay's real shelf (make relay-run + a pushed catalog): every screen, no sign-in, nothing paid.
	cd "$(CARDS_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(CARDS_WEB_PORT) -t lib/dev/cards_preview.dart --dart-define=CARDS_PREVIEW_RELAY=$(or $(CARDS_RELAY_URL),http://127.0.0.1:8091)

catalog-bnplus-limits: ## Read BN Plus's per-order Max for every card (portal, read-only) and write max_quantity into ops/catalog/catalog.json.
	set -a; . relay/.env; set +a; cd ops/catalog && python3 tools/bnplus_limits.py --apply

cards-bundle-art: ## Render the bundle artworks (ops/catalog/logos/bundles, 800x500 PNG) the way the shelf's tiles are drawn.
	python3 ops/catalog/tools/bundle_art.py

cards-bundle-shelf: ## The live shelf with bundles on it, on :8099, for trying bundles before the relay serves them (then: make cards-preview-live CARDS_RELAY_URL=http://127.0.0.1:8099).
	python3 cards/tool/bundle_shelf.py

cards-splash: cards-install ## Lay out the card app's Android 12 splash icon from the Daftar mark, check the opening's trace against the logo, and regenerate the native splash (Android, iOS, web).
	cd "$(CARDS_DIR)" && $(FLUTTER) test tool/render_splash_test.dart && $(FLUTTER) pub run flutter_native_splash:create

frontend-preview: frontend-install ## Run the stock-count UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/stock_count_preview.dart

frontend-dashboard-preview: frontend-install ## Run the owner-dashboard UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/dashboard_preview.dart

frontend-cameras-preview: frontend-install ## Run the camera (DVR/NVR) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/cameras_preview.dart

frontend-integrations-preview: frontend-install ## Run the Shop Settings integrations UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/integrations_preview.dart

frontend-recharge-preview: frontend-install ## Run the POS top-up (recharge) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/recharge_preview.dart

frontend-portal-payments-preview: frontend-install ## Run the "LNET top-ups done on the website" UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/portal_payments_preview.dart

frontend-printers-preview: frontend-install ## Run the device printers (jobs + editor) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/printers_preview.dart

frontend-checkout-result-preview: frontend-install ## Run the sale-result dialog preview harness (?screen=board|working|success-card|failure-credit|…, &theme=dark).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/checkout_result_preview.dart

frontend-purchase-result-preview: frontend-install ## Run the purchase-order result dialog live over a fake server (?scenario=counted|tracked|partial|invoice-taken|cost|offline|receive-fails|saved, &theme=dark).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/purchase_result_preview.dart

camera-rig: docker-check ## Start the camera rig (MediaMTX + fake DVR + fake ONVIF).
	docker compose -f $(CAMERA_RIG) up -d --build
	@# The fake DVR encodes its frames with ffmpeg at boot, so it answers a
	@# second or two after the container starts. Wait for the trap rather than
	@# printing a health check that was always going to miss.
	@for i in $$(seq 1 30); do \
		curl -sf localhost:8090/health >/dev/null 2>&1 && break; \
		sleep 1; \
	done
	@echo "rig up — RTSP rtsp://localhost:8554/shop | DVR :8090 | ONVIF :8091"
	@curl -sf localhost:8090/health || echo "fake DVR did not come up; make camera-rig-logs"

camera-rig-stop: docker-check ## Stop the camera rig.
	docker compose -f $(CAMERA_RIG) down

camera-rig-logs: docker-check ## Tail the camera rig's logs.
	docker compose -f $(CAMERA_RIG) logs -f

camera-rig-test: camera-rig backend-install ## Run the surveillance tests that need the rig.
	$(MANAGE) test apps.surveillance.test_rig

frontend-operations-preview: frontend-install ## Run the operations UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/operations_preview.dart

frontend-categories-preview: frontend-install ## Run the categories UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/categories_preview.dart

frontend-navigation-preview: frontend-install ## Run the navigation drawer/rail preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/navigation_preview.dart

frontend-moamalat-preview: frontend-install ## Run the Moamalat card-verification UI preview harness (?screen=board|unon :8088 (/?screen=walk|home|home-live|notice|welcome|waiting|inbox|message|link|ended|busy|web, &theme=dark)ed|alive|at-risk|reauth|switched|sheet).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/moamalat_preview.dart

frontend-bulk-price-preview: frontend-install ## Run the rule-driven bulk price editor UI preview harness (?screen=editor|filtered|selection|history|board, &dark=1).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/bulk_price_preview.dart

frontend-reorder-preview: frontend-install ## Run the reorder queue preview harness (?screen=queue|selected|empty|board, &dark=1).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/reorder_preview.dart

frontend-bulk-tracking-preview: frontend-install ## Run the bulk expiry-tracking page + expiry reminder preview harness (?screen=tracking|previewed|filtered|selection|reminder|board, &dark=1).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/bulk_tracking_preview.dart

frontend-treasury-preview: frontend-install ## Run the treasury (money position) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/treasury_preview.dart

frontend-balances-preview: frontend-install ## Run the customer/supplier/employee balance UI preview harness (?screen=customer|supplier|entry|receive|record|create|employee|loan).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/balances_preview.dart

frontend-employee-loans-preview: frontend-install ## Run the employee-loan UI preview harness (?screen=new|request|payroll|payroll-empty|payroll-due|add-plan|custom-run|account|picker, &theme=dark).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/employee_loans_preview.dart

frontend-reports-preview: frontend-install ## Run the reports screen UI preview harness (any report via ?report=) as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/reports_preview.dart

frontend-document-trail-preview: frontend-install ## Run the document lifecycle (trail + retraction) UI preview harness.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/document_trail_preview.dart

frontend-users-preview: frontend-install ## Run the users + roles/permissions UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/users_preview.dart

frontend-discounts-preview: frontend-install ## Run the discounts UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/discounts_preview.dart

frontend-purchasing-preview: frontend-install ## Run the purchase-order details + navigation UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/purchasing_preview.dart

frontend-pos-preview: frontend-install ## Run the POS/purchasing catalog UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/pos_preview.dart

frontend-units-preview: frontend-install ## Run the units-of-measure management UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/units_preview.dart

frontend-scales-preview: frontend-install ## Run the weighing-scale (label rules + PLU push) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/scales_preview.dart

.PHONY: frontend-search-misses-preview
frontend-search-misses-preview: frontend-install ## Run the searched-but-not-found worklist UI preview harness (?screen=open|resolved|all|empty) as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/search_misses_preview.dart

frontend-camera-wedge-preview: frontend-install ## Run the counter-camera UI preview harness (F8 panel + settings; ?screen=board|panel|settings).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/camera_wedge_preview.dart

frontend-calculator-preview: frontend-install ## Run the floating calculator (F12) preview harness (?screen=board|live).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/calculator_preview.dart

frontend-product-units-editor-preview: frontend-install ## Run the product-form units + packaging-barcode editor preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/product_units_editor_preview.dart

frontend-product-form-preview: frontend-install ## Run the product + variant form (duplicate SKU/barcode feedback) preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/product_form_preview.dart

frontend-command-palette-preview: frontend-install ## Run the global command palette UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/command_palette_preview.dart

frontend-price-checker-preview: frontend-install ## Run the price-checker settings UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/price_checker_preview.dart

frontend-price-checker-kiosk-preview: frontend-install ## Run the customer-facing price-checker kiosk UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/price_checker_kiosk_preview.dart

frontend-ai-preview: frontend-install ## Run the AI assistant UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/ai_chat_preview.dart

frontend-ai-ui-preview: frontend-install ## Run the AI generated-UI (catalog) preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/ai_ui_preview.dart

frontend-remote-sessions-preview: frontend-install ## Run the remote sessions («الجلسات عن بُعد») preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/remote_sessions_preview.dart

frontend-export-ai-catalog: frontend-install ## Re-export the AI UI catalog contract the backend validates against.
	cd "$(FRONTEND_DIR)" && POINTY_WRITE_AI_CATALOG=1 $(FLUTTER) test test/features/ai/ui/ai_catalog_export_test.dart

frontend-bake-flags: ## Re-bake every country flag into the client from ops/catalog/flags (assets/flags + bundled_flags.dart).
	cd "$(FRONTEND_DIR)" && python3 tool/bake_flags.py

frontend-theme-preview: frontend-install ## Run the light/dark theme gallery preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/theme_preview.dart

frontend-shop-setup-preview: frontend-install ## Run the first-run shop-setup wizard preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/shop_setup_preview.dart

frontend-migration-preview: frontend-install ## Run the data-migration settings UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/migration_preview.dart

frontend-invoice-attribution-preview: frontend-install ## Run the invoice cashier/drawer-session attribution UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/invoice_attribution_preview.dart

frontend-register-session-preview: frontend-install ## Run the register-session summary + Z-Report UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/register_session_preview.dart

frontend-learning-preview: frontend-install ## Run the learning (in-app guides) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/learning_preview.dart

frontend-app-update-preview: frontend-install ## Run the "update ready" dialog preview harness (?screen=board|live, &theme=dark).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/app_update_preview.dart

frontend-subscription-preview: frontend-install ## Run the subscription / relay status settings UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/subscription_preview.dart

frontend-marketing-preview: frontend-install ## Run the marketing harness (?screen=updates|attendance|attendance-device|payroll|product-fx|exchange-rates|pos-serial, &theme=dark).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/marketing_preview.dart

marketing-site: ## Serve the دفتر product page (marketing/website) at http://127.0.0.1:8095.
	cd marketing/website && python3 -m http.server 8095 --bind 127.0.0.1

marketing-site-capture: ## Re-record every screenshot and clip on the product page from the real app harnesses.
	marketing/website/capture/run.sh

marketing-site-dist: ## Build the dftr.ly upload: marketing/website/dist/site/ and dist/dftr-site.zip (for public_html).
	marketing/website/deploy/build.sh

marketing-pos-tour: ## Rebuild the vertical POS tour film from the real app (marketing/film -> marketing/promo/out/daftar-pos-tour.mp4).
	marketing/film/run.sh

frontend-wallet-preview: frontend-install ## Run the Daftar wallet (balance, Dafa top-up sheet with every method, history) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/wallet_preview.dart

.PHONY: frontend-voucher-menu-preview
frontend-voucher-menu-preview: frontend-install ## Run the till's «كروت دفتر» voucher menu preview harness (?screen=board|menu|menu-dark|sheet|sheet-countries|cashier|manager|empty|error|loading|account|account-telegram|account-gift|requests|requests-notice).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/voucher_menu_preview.dart

.PHONY: frontend-services-preview
frontend-services-preview: frontend-install ## Run the till's «كروت دفتر» direct services (airtime, bills) preview harness (?screen=strip|airtime|airtime-ready|bills|bill:electricity:ng:summary|bill:tv:ml:amount|bill:water|empty|error|loading, add -test for the relay on its sandbox supplier, -dark or &scale=1.3).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/services_preview.dart

frontend-messaging-preview: frontend-install ## Run the SMS (relay/Resala) settings UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/messaging_preview.dart

frontend-user-settings-preview: frontend-install ## Run the account settings (profile / password / loans) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/user_settings_preview.dart

frontend-conversations-preview: frontend-install ## Run the customer conversations (CRM on :8088 (/?screen=walk|home|home-live|notice|welcome|waiting|inbox|message|link|ended|busy|web, &theme=dark)) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/conversations_preview.dart

frontend-campaigns-preview: frontend-install ## Run the campaign editor / approval (CRM) UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/campaigns_preview.dart

frontend-login-preview: frontend-install ## Run the login screen UI preview harness as a local web server.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d web-server --web-hostname $(WEB_HOST) --web-port $(WEB_PORT) -t lib/dev/login_preview.dart

frontend-test: frontend-install ## Run Flutter tests.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) test

CAMERA_WEDGE_DIR := $(FRONTEND_DIR)/packages/pointy_camera_wedge
CAMERA_WEDGE_BUILD ?= $(CAMERA_WEDGE_DIR)/build/native-tests
CMAKE ?= cmake

frontend-camera-wedge-test: ## Build and run the native counter-camera wedge tests (C++, drawn barcodes) and its Dart FFI tests. Needs CMake.
	$(CMAKE) -S "$(CAMERA_WEDGE_DIR)/src" -B "$(CAMERA_WEDGE_BUILD)" -DCMAKE_BUILD_TYPE=Release -DPCW_BUILD_TESTS=ON
	$(CMAKE) --build "$(CAMERA_WEDGE_BUILD)" --parallel
	"$(CAMERA_WEDGE_BUILD)/pcw_tests"
	cd "$(CAMERA_WEDGE_DIR)" && $(FLUTTER) pub get && \
		POINTY_CAMERA_WEDGE_LIBRARY="$$(ls "$(abspath $(CAMERA_WEDGE_BUILD))"/libpointy_camera_wedge.* | head -n 1)" $(FLUTTER) test

CAMERA_WEDGE_LINUX_RIG ?= pointy-camera-wedge-linux-rig
CAMERA_WEDGE_LINUX_RIG_DIR := $(abspath $(CAMERA_WEDGE_DIR))/src/tools/linux_rig
# Set to keep the rig's image (about 1.4 GB) between runs instead of
# downloading its packages again every time.
CAMERA_WEDGE_LINUX_RIG_KEEP ?=

frontend-camera-wedge-linux: docker-check ## Test the counter-camera wedge's Linux (V4L2) backend against a real Ubuntu kernel under QEMU, from any machine with Docker: vivid + v4l2loopback cameras, barcodes as YUYV and MJPEG, unplug, stall, permissions. Leaves nothing behind unless CAMERA_WEDGE_LINUX_RIG_KEEP=1.
	@docker image inspect "$(CAMERA_WEDGE_LINUX_RIG)" >/dev/null 2>&1 || { \
		docker rm -f -v "$(CAMERA_WEDGE_LINUX_RIG)-setup" >/dev/null 2>&1; \
		docker run --name "$(CAMERA_WEDGE_LINUX_RIG)-setup" -v "$(CAMERA_WEDGE_LINUX_RIG_DIR):/rig:ro" \
			ubuntu:24.04 bash /rig/setup.sh && \
		docker commit "$(CAMERA_WEDGE_LINUX_RIG)-setup" "$(CAMERA_WEDGE_LINUX_RIG)" >/dev/null; \
		rc=$$?; docker rm -f -v "$(CAMERA_WEDGE_LINUX_RIG)-setup" >/dev/null 2>&1; exit $$rc; }
	@rc=0; docker run --rm $$( [ -e /dev/kvm ] && echo --device /dev/kvm ) \
		-v "$(abspath $(CAMERA_WEDGE_DIR)):/pkg:ro" -v "$(CAMERA_WEDGE_LINUX_RIG_DIR):/rig:ro" \
		"$(CAMERA_WEDGE_LINUX_RIG)" bash /rig/boot.sh || rc=$$?; \
	if [ -z "$(CAMERA_WEDGE_LINUX_RIG_KEEP)" ]; then docker image rm "$(CAMERA_WEDGE_LINUX_RIG)" >/dev/null; \
	else echo "kept the rig image; make frontend-camera-wedge-linux-clean removes it"; fi; \
	exit $$rc

frontend-camera-wedge-linux-clean: ## Remove the Linux rig's image, kept by CAMERA_WEDGE_LINUX_RIG_KEEP=1.
	-docker rm -f -v "$(CAMERA_WEDGE_LINUX_RIG)-setup" >/dev/null 2>&1
	-docker image rm "$(CAMERA_WEDGE_LINUX_RIG)"

frontend-e2e: frontend-install ## Run Flutter end-to-end pilot flow tests.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) test test/e2e

frontend-analyze: frontend-install ## Run Flutter analyzer.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) analyze

frontend-format: ## Format Flutter source and tests.
	cd "$(FRONTEND_DIR)" && dart format lib test

relay-install: ## Download relay Go modules.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" $(GO) mod download

relay-format: ## Format relay source.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" $(GO) fmt ./...

relay-airalo-fake: ## Serve a fake Airalo Partner API on :8097 for local eSIM runs (POINTY_RELAY_AIRALO_URL=http://127.0.0.1:8097).
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" go run ./internal/airalo/airalofake/serve

relay-check: ## Run relay static checks.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" $(GO) vet ./...

relay-test: ## Run relay tests.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" $(GO) test ./...

relay-production-test: ## Run opt-in relay production E2E tests against PostgreSQL and Redis.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		POINTY_RELAY_PRODUCTION_E2E=1 \
		POINTY_RELAY_E2E_DATABASE_URL="$(RELAY_E2E_DATABASE_URL)" \
		POINTY_RELAY_E2E_REDIS_URL="$(RELAY_E2E_REDIS_URL)" \
		$(GO) test -count=1 ./internal/e2e

relay-fleet-test: ## Run the opt-in relay fleet E2E tests (two nodes, balancer, Redis, many connectors).
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		POINTY_RELAY_TUNNEL_E2E=1 \
		POINTY_RELAY_E2E_REDIS_URL="$(RELAY_E2E_REDIS_URL)" \
		POINTY_RELAY_TEST_REDIS_URL="$(RELAY_E2E_REDIS_URL)" \
		$(GO) test -count=1 -timeout 15m -run 'TestTunnelFleet|TestRedis' ./internal/e2e ./internal/relay

relay-console-install: ## Install the operator console web app's dependencies.
	cd "$(RELAY_DIR)/console-ui" && npm ci --no-audit --no-fund

relay-console-build: relay-console-install ## Build the operator console into the relay binary's embedded files.
	cd "$(RELAY_DIR)/console-ui" && npm run build

relay-console-check: relay-console-install ## Type-check the operator console web app.
	cd "$(RELAY_DIR)/console-ui" && npm run typecheck

relay-console-preview: relay-console-build ## Run a throwaway relay with the console at http://localhost:8191/console/.
	bash "$(RELAY_DIR)/console-ui/scripts/dev-relay.sh"

.PHONY: relay-mcp relay-mcp-token
relay-mcp: relay-console-build ## Run a throwaway relay with the Claude connector (read-only MCP) at http://localhost:8191/mcp, beside the console.
	bash "$(RELAY_DIR)/console-ui/scripts/dev-relay.sh"

relay-mcp-token: ## Mint a read-only MCP token on that throwaway relay (NAME="local agent", DAYS=7).
	bash "$(RELAY_DIR)/console-ui/scripts/dev-relay.sh" mcp-token "$(or $(NAME),local agent)" "$(or $(DAYS),7)"

relay-console-dev: ## Live-reload the console app on :5173 (start the relay with CONSOLE_DEV_ORIGIN=http://localhost:5173).
	cd "$(RELAY_DIR)/console-ui" && npm run dev

relay-openserp: docker-check ## Run a local OpenSERP (image search engine) on 127.0.0.1:7000; point the relay at it with RELAY_OPENSERP_BASE_URL=http://127.0.0.1:7000.
	docker run -d --rm --init --name pointy-openserp -p 127.0.0.1:7000:7000 karust/openserp:0.8.14 serve -a 0.0.0.0 -p 7000

relay-openserp-stop: ## Stop the local OpenSERP container.
	docker stop pointy-openserp

relay-run: ## Run the relay server.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		POINTY_RELAY_ADMIN_TOKEN="$(RELAY_ADMIN_TOKEN)" \
		POINTY_RELAY_ADMIN_HTTP_ADDR="$(RELAY_ADMIN_HTTP_ADDR)" \
		POINTY_RELAY_DATABASE_URL="$(RELAY_DATABASE_URL)" \
		POINTY_RELAY_REDIS_URL="$(RELAY_REDIS_URL)" \
		POINTY_RELAY_NODE_ID="$(RELAY_NODE_ID)" \
		POINTY_RELAY_NODE_INTERNAL_URL="$(RELAY_NODE_INTERNAL_URL)" \
		POINTY_RELAY_NODE_PROXY_TOKEN="$(RELAY_NODE_PROXY_TOKEN)" \
		POINTY_RELAY_DRAINING="$(RELAY_DRAINING)" \
		POINTY_RELAY_ALLOW_INSECURE_NODE_PROXY="$(RELAY_ALLOW_INSECURE_NODE_PROXY)" \
		POINTY_RELAY_TICKET_TTL="$(RELAY_TICKET_TTL)" \
		POINTY_RELAY_TICKET_REFRESH_TTL="$(RELAY_TICKET_REFRESH_TTL)" \
		POINTY_RELAY_STREAM_OPEN_TIMEOUT="$(RELAY_STREAM_OPEN_TIMEOUT)" \
		POINTY_RELAY_REQUEST_TIMEOUT="$(RELAY_REQUEST_TIMEOUT)" \
		POINTY_RELAY_MAX_REQUEST_BODY_BYTES="$(RELAY_MAX_REQUEST_BODY_BYTES)" \
		POINTY_RELAY_MAX_RESPONSE_BODY_BYTES="$(RELAY_MAX_RESPONSE_BODY_BYTES)" \
		POINTY_RELAY_MAX_CONCURRENT_REQUESTS="$(RELAY_MAX_CONCURRENT_REQUESTS)" \
		POINTY_RELAY_RATE_LIMIT_WINDOW="$(RELAY_RATE_LIMIT_WINDOW)" \
		POINTY_RELAY_RATE_LIMIT_RELAY_REQUESTS="$(RELAY_RATE_LIMIT_RELAY_REQUESTS)" \
		POINTY_RELAY_RATE_LIMIT_TICKET_ISSUE="$(RELAY_RATE_LIMIT_TICKET_ISSUE)" \
		POINTY_RELAY_RATE_LIMIT_TICKET_REFRESH="$(RELAY_RATE_LIMIT_TICKET_REFRESH)" \
		POINTY_RELAY_FULUS_TOKEN="$(RELAY_FULUS_TOKEN)" \
		POINTY_RELAY_FULUS_BASE_URL="$(RELAY_FULUS_BASE_URL)" \
		POINTY_RELAY_FULUS_WEBHOOK_SECRET="$(RELAY_FULUS_WEBHOOK_SECRET)" \
		POINTY_RELAY_FULUS_POLL_INTERVAL="$(RELAY_FULUS_POLL_INTERVAL)" \
		POINTY_RELAY_OPENROUTER_API_KEY="$(RELAY_OPENROUTER_API_KEY)" \
		POINTY_RELAY_OPENROUTER_BASE_URL="$(RELAY_OPENROUTER_BASE_URL)" \
		POINTY_RELAY_AI_MODEL_FAST="$(RELAY_AI_MODEL_FAST)" \
		POINTY_RELAY_AI_MODEL_SMART="$(RELAY_AI_MODEL_SMART)" \
		POINTY_RELAY_AI_MODEL_FRONTIER="$(RELAY_AI_MODEL_FRONTIER)" \
		POINTY_RELAY_AI_DEFAULT_TIER="$(RELAY_AI_DEFAULT_TIER)" \
		POINTY_RELAY_AI_REQUEST_TIMEOUT="$(RELAY_AI_REQUEST_TIMEOUT)" \
		POINTY_RELAY_AI_RATE_LIMIT="$(RELAY_AI_RATE_LIMIT)" \
		POINTY_RELAY_AI_VISION_MODEL="$(RELAY_AI_VISION_MODEL)" \
		POINTY_RELAY_AI_LIMIT_5H="$(RELAY_AI_LIMIT_5H)" \
		POINTY_RELAY_AI_LIMIT_5H_WINDOW="$(RELAY_AI_LIMIT_5H_WINDOW)" \
		POINTY_RELAY_AI_LIMIT_WEEKLY="$(RELAY_AI_LIMIT_WEEKLY)" \
		POINTY_RELAY_AI_LIMIT_WEEKLY_WINDOW="$(RELAY_AI_LIMIT_WEEKLY_WINDOW)" \
		POINTY_RELAY_AI_MAX_IMAGES="$(RELAY_AI_MAX_IMAGES)" \
		POINTY_RELAY_AI_MAX_REQUEST_BYTES="$(RELAY_AI_MAX_REQUEST_BYTES)" \
		POINTY_RELAY_OPENSERP_BASE_URL="$(RELAY_OPENSERP_BASE_URL)" \
		POINTY_RELAY_RESALA_API_TOKEN="$(RELAY_RESALA_API_TOKEN)" \
		POINTY_RELAY_RESALA_BASE_URL="$(RELAY_RESALA_BASE_URL)" \
		POINTY_RELAY_SMS_TEMPLATES='$(RELAY_SMS_TEMPLATES)' \
		POINTY_RELAY_SMS_TEST_MODE="$(or $(RELAY_SMS_TEST_MODE),true)" \
		POINTY_RELAY_SMS_RATE_LIMIT="$(RELAY_SMS_RATE_LIMIT)" \
		POINTY_RELAY_SMS_REQUEST_TIMEOUT="$(RELAY_SMS_REQUEST_TIMEOUT)" \
		POINTY_RELAY_SMS_MAX_VARIABLE_RUNES="$(RELAY_SMS_MAX_VARIABLE_RUNES)" \
		POINTY_RELAY_SMS_DELIVERY_SYNC_INTERVAL="$(RELAY_SMS_DELIVERY_SYNC_INTERVAL)" \
		POINTY_RELAY_VOUCHERS_TEST_MODE="$(or $(RELAY_VOUCHERS_TEST_MODE),true)" \
		POINTY_RELAY_CUSTOMER_OTP_TEST_MODE="$(or $(RELAY_CUSTOMER_OTP_TEST_MODE),true)" \
		POINTY_RELAY_CUSTOMER_WEB_ORIGINS="$(or $(RELAY_CUSTOMER_WEB_ORIGINS),http://127.0.0.1:$(CARDS_WEB_APP_PORT),http://localhost:$(CARDS_WEB_APP_PORT),http://127.0.0.1:$(CARDS_WEB_PORT),http://localhost:$(CARDS_WEB_PORT))" \
		POINTY_RELAY_VOUCHER_STOCK_KEY="$(RELAY_VOUCHER_STOCK_KEY)" \
		POINTY_RELAY_ALLOW_INSECURE_HTTP="$(RELAY_ALLOW_INSECURE_HTTP)" \
		POINTY_RELAY_ALLOW_INSECURE_CONNECTOR="$(RELAY_ALLOW_INSECURE_CONNECTOR)" \
		POINTY_RELAY_HTTP_TLS_CERT="$(RELAY_HTTP_TLS_CERT)" \
		POINTY_RELAY_HTTP_TLS_KEY="$(RELAY_HTTP_TLS_KEY)" \
		POINTY_RELAY_HTTP_TLS_SERVER_NAME="$(RELAY_HTTP_TLS_SERVER_NAME)" \
		POINTY_RELAY_HTTP_CLIENT_CA="$(RELAY_HTTP_CLIENT_CA)" \
		POINTY_RELAY_REQUIRE_ADMIN_CLIENT_CERT="$(RELAY_REQUIRE_ADMIN_CLIENT_CERT)" \
		POINTY_RELAY_PRODUCTION="$(RELAY_PRODUCTION)" \
		POINTY_RELAY_CONNECTOR_TLS_CERT="$(RELAY_CONNECTOR_TLS_CERT)" \
		POINTY_RELAY_CONNECTOR_TLS_KEY="$(RELAY_CONNECTOR_TLS_KEY)" \
		POINTY_RELAY_CONNECTOR_TLS_SERVER_NAME="$(RELAY_CONNECTOR_TLS_SERVER_NAME)" \
		POINTY_RELAY_CONNECTOR_CLIENT_CA="$(RELAY_CONNECTOR_CLIENT_CA)" \
		POINTY_RELAY_CONNECTOR_CLIENT_CA_KEY="$(RELAY_CONNECTOR_CLIENT_CA_KEY)" \
		POINTY_RELAY_CONNECTOR_CLIENT_CERT_TTL="$(RELAY_CONNECTOR_CLIENT_CERT_TTL)" \
		POINTY_RELAY_AUTO_TLS="$(RELAY_AUTO_TLS)" \
		POINTY_RELAY_GENERATED_TLS_CA_TTL="$(RELAY_GENERATED_TLS_CA_TTL)" \
		POINTY_RELAY_GENERATED_TLS_SERVER_CERT_TTL="$(RELAY_GENERATED_TLS_SERVER_CERT_TTL)" \
		POINTY_RELAY_GENERATED_TLS_ROTATION_WINDOW="$(RELAY_GENERATED_TLS_ROTATION_WINDOW)" \
		$(GO) run ./cmd/pointy-relay server \
		--http "$(RELAY_HTTP_ADDR)" \
		--connector "$(RELAY_CONNECTOR_ADDR)"

relay-connector: ## Run the on-prem relay connector beside a local backend.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		POINTY_RELAY_CONNECTOR_TOKEN="$(RELAY_CONNECTOR_TOKEN)" \
		POINTY_RELAY_CONNECTOR_SETUP_TOKEN="$(RELAY_CONNECTOR_SETUP_TOKEN)" \
		POINTY_RELAY_CONNECTOR_CONFIG_URL="$(RELAY_CONNECTOR_CONFIG_URL)" \
		POINTY_RELAY_CONNECTOR_STATE_FILE="$(RELAY_CONNECTOR_STATE_FILE)" \
		POINTY_RELAY_ALLOW_INSECURE_CONNECTOR="$(RELAY_ALLOW_INSECURE_CONNECTOR)" \
		POINTY_RELAY_TLS_CA="$(RELAY_TLS_CA)" \
		POINTY_RELAY_TLS_CERT="$(RELAY_TLS_CERT)" \
		POINTY_RELAY_TLS_KEY="$(RELAY_TLS_KEY)" \
		POINTY_RELAY_TLS_SERVER_NAME="$(RELAY_TLS_SERVER_NAME)" \
		POINTY_RELAY_CONNECTOR_REQUEST_TIMEOUT="$(RELAY_CONNECTOR_REQUEST_TIMEOUT)" \
		POINTY_RELAY_CONNECTOR_MAX_CONCURRENT_REQUESTS="$(RELAY_CONNECTOR_MAX_CONCURRENT_REQUESTS)" \
		POINTY_RELAY_CONNECTOR_CLIENT_CERT_ROTATION_WINDOW="$(RELAY_CONNECTOR_CLIENT_CERT_ROTATION_WINDOW)" \
		$(GO) run ./cmd/pointy-relay connector \
		--relay "$(RELAY_CONNECTOR_ADDR)" \
		--backend "$(RELAY_BACKEND_URL)"

relay-connector-remote: ## Run the connector against the remote hosted relay (used by dev-remote).
	@printf 'Waiting for backend'
	@until curl -sf http://$(API_HOST):$(API_PORT)/healthz/ >/dev/null 2>&1; do \
		printf '.'; sleep 1; \
	done; printf ' ready.\n'
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		POINTY_RELAY_CONNECTOR_SETUP_TOKEN="$$(cat '$(RELAY_REMOTE_TOKEN_FILE)')" \
		POINTY_RELAY_CONNECTOR_STATE_FILE="$(RELAY_REMOTE_CONNECTOR_STATE_FILE)" \
		POINTY_RELAY_ALLOW_INSECURE_CONNECTOR=false \
		POINTY_RELAY_TLS_SERVER_NAME="$(RELAY_REMOTE_HOST)" \
		POINTY_RELAY_CONNECTOR_REQUEST_TIMEOUT="$(RELAY_CONNECTOR_REQUEST_TIMEOUT)" \
		POINTY_RELAY_CONNECTOR_MAX_CONCURRENT_REQUESTS="$(RELAY_CONNECTOR_MAX_CONCURRENT_REQUESTS)" \
		POINTY_RELAY_CONNECTOR_CLIENT_CERT_ROTATION_WINDOW="$(RELAY_CONNECTOR_CLIENT_CERT_ROTATION_WINDOW)" \
		$(GO) run ./cmd/pointy-relay connector \
		--relay "$(RELAY_REMOTE_CONNECTOR_DIAL)" \
		--backend "$(RELAY_BACKEND_URL)"

relay-migrate: ## Apply relay PostgreSQL migrations.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		$(GO) run ./cmd/pointy-relay migrate --database-url "$(RELAY_DATABASE_URL)"

relay-provision: ## Provision a local relay installation and print one-time tokens.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		$(GO) run ./cmd/pointy-relay provision --database-url "$(RELAY_DATABASE_URL)"

relay-subscription-update: ## Update company-owned relay subscription state through the relay admin API.
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		$(GO) run ./cmd/pointy-relay subscription update \
		--control-url "$(RELAY_CONTROL_URL)" \
		--admin-token "$(RELAY_ADMIN_TOKEN)" \
		--allow-insecure-control="$(RELAY_ALLOW_INSECURE_CONTROL)" \
		--control-ca "$(RELAY_CONTROL_CA)" \
		--control-client-cert "$(RELAY_CONTROL_CLIENT_CERT)" \
		--control-client-key "$(RELAY_CONTROL_CLIENT_KEY)" \
		--control-tls-server-name "$(RELAY_CONTROL_TLS_SERVER_NAME)" \
		--installation-id "$(RELAY_SUBSCRIPTION_INSTALLATION_ID)" \
		--actor "$(RELAY_SUBSCRIPTION_ACTOR)" \
		--reason "$(RELAY_SUBSCRIPTION_REASON)" \
		--relay-enabled "$(RELAY_SUBSCRIPTION_RELAY_ENABLED)" \
		--subscription-active "$(RELAY_SUBSCRIPTION_ACTIVE)" \
		--ai-enabled "$(RELAY_SUBSCRIPTION_AI_ENABLED)" \
		--subscription-ends-at "$(RELAY_SUBSCRIPTION_ENDS_AT)" \
		--clear-subscription-end="$(RELAY_SUBSCRIPTION_CLEAR_END)"

relay-cli: ## Build the operator CLI into the gitignored ops/ workspace (keeps ops/.env).
	@OPS_DIR="$(abspath $(OPS_DIR))" GO="$(GO)" GO_CACHE="$(abspath $(GO_CACHE))" GO_MOD_CACHE="$(abspath $(GO_MOD_CACHE))" \
		RELAY_REMOTE_HOST="$(RELAY_REMOTE_HOST)" ./scripts/build-operator-cli.sh

relay-remote-mint: ## Mint an enrollment token on the remote relay for dev-remote (operator step; needs RELAY_REMOTE_ADMIN_TOKEN). Copy the printed pte1.xxx token to backend/.env POINTY_RELAY_ENROLLMENT_TOKEN.
	@test -n "$(RELAY_REMOTE_ADMIN_TOKEN)" || { \
		printf "\nSet RELAY_REMOTE_ADMIN_TOKEN to the $(RELAY_REMOTE_HOST) admin token (operator only):\n"; \
		printf "  make relay-remote-mint RELAY_REMOTE_ADMIN_TOKEN=...\n\n"; \
		exit 1; \
	}
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		$(GO) run ./cmd/pointy-relay enrollment mint \
		--count 1 \
		--control-url "https://$(RELAY_REMOTE_HOST)" \
		--admin-token "$(RELAY_REMOTE_ADMIN_TOKEN)"

relay-remote-activate: backend-env backend-install ## Activate the locally-enrolled install's subscription on the REMOTE relay (operator step; needs RELAY_REMOTE_ADMIN_TOKEN).
	@test -n "$(RELAY_REMOTE_ADMIN_TOKEN)" || { \
		printf "\nSet RELAY_REMOTE_ADMIN_TOKEN to the $(RELAY_REMOTE_HOST) admin token (operator only):\n"; \
		printf "  make relay-remote-activate RELAY_REMOTE_ADMIN_TOKEN=...\n\n"; \
		exit 1; \
	}
	@id=$$($(MANAGE) shell -c "from apps.core.models import RelayInstallation as R; i=R.load(); print(i.installation_id if i else '')" 2>/dev/null | tail -n 1); \
	test -n "$$id" || { printf "\nNo local RelayInstallation yet — run 'make dev-remote' once to enroll first.\n\n"; exit 1; }; \
	printf "Activating subscription for %s on $(RELAY_REMOTE_HOST)...\n" "$$id"; \
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		$(GO) run ./cmd/pointy-relay subscription enable "$$id" \
		--control-url "https://$(RELAY_REMOTE_HOST)" \
		--admin-token "$(RELAY_REMOTE_ADMIN_TOKEN)"

relay-remote-provision: ## Provision an installation on the REMOTE relay and print its one-time scoped tokens for backend/.env (operator step; needs RELAY_REMOTE_ADMIN_TOKEN).
	@test -n "$(RELAY_REMOTE_ADMIN_TOKEN)" || { \
		printf "\nSet RELAY_REMOTE_ADMIN_TOKEN to the $(RELAY_REMOTE_HOST) admin token (operator only):\n"; \
		printf "  make relay-remote-provision RELAY_REMOTE_ADMIN_TOKEN=...\n\n"; \
		exit 1; \
	}
	cd "$(RELAY_DIR)" && GOCACHE="$(abspath $(GO_CACHE))" GOMODCACHE="$(abspath $(GO_MOD_CACHE))" \
		$(GO) run ./cmd/pointy-relay installations provision \
		--control-url "https://$(RELAY_REMOTE_HOST)" \
		--admin-token "$(RELAY_REMOTE_ADMIN_TOKEN)" \
		--business-id "$(RELAY_REMOTE_BUSINESS_ID)" \
		--shop-name "$(RELAY_REMOTE_SHOP_NAME)" \
		--relay-enabled --subscription-active

onprem-test: ## Run the on-prem update engine unit tests (pure bash; no Docker, no network).
	bash deploy/onprem/tests/run-tests.sh

onprem-keeper-revision: ## Raise the WSL keeper's revision after changing keep-pointy-running.ps1 (CI refuses a change without one).
	bash deploy/onprem/wsl/keeper-revision.sh bump

onprem-rehearsal: docker-check ## Rehearse real updates against real Docker (installs throwaway shops; needs Go).
	bash deploy/onprem/tests/rehearsal/run-rehearsal.sh $(REHEARSAL)

onprem-rehearsal-clean: ## Reclaim the rehearsal's cached images, bundles and any leftover shops.
	bash deploy/onprem/tests/rehearsal/run-rehearsal.sh clean

onprem-move-test: docker-check ## Export a shop with move-server.sh and import it on a second machine (two throwaway Docker-in-Docker containers).
	bash deploy/onprem/tests/move-server-roundtrip.sh

upgrade-rehearsal: postgres-ready ## Upgrade a POPULATED shop from the last release to this one (UPGRADE_FROM/UPGRADE_TO).
	$(VENV)/bin/python scripts/rehearse_upgrade.py $(UPGRADE_FROM) $(UPGRADE_TO)

upgrade-check: postgres-ready ## Could the last release's backend write to this release's schema? (live-update safety)
	$(VENV)/bin/python scripts/check_upgrade_compatibility.py $(UPGRADE_FROM)

android-release-key: ## ONE-TIME: create the Android release key, store its GitHub secrets, pin its certificate (see README).
	bash scripts/android-release-key.sh

format: frontend-l10n frontend-format relay-format ## Format all currently scaffolded code.

check: backend-check frontend-analyze relay-check ## Run non-mutating project checks.

test: backend-test frontend-test relay-test onprem-test ## Run backend, frontend, relay, and on-prem update engine tests.

e2e: frontend-e2e ## Run opt-in end-to-end tests.

dev: redis backend-dev-migrate ## Run Redis, Django, and Flutter web together.
	$(MAKE) -j2 backend-run frontend-web

dev-local: backend-dev-migrate ## Run local Redis, Django, and Flutter web together without Docker.
	$(MAKE) -j3 redis-local backend-run frontend-web

dev-no-redis: backend-dev-migrate ## Run Django and Flutter web without starting Redis.
	$(MAKE) -j2 backend-run frontend-web

postgres-ready: docker-check ## Wait until PostgreSQL accepts connections.
	@printf 'Waiting for PostgreSQL'
	@for i in $$(seq 1 60); do \
		if docker compose exec -T postgres pg_isready -U postgres >/dev/null 2>&1; then \
			echo ' ready.'; exit 0; \
		fi; \
		printf '.'; sleep 1; \
	done; \
	echo ' not ready after 60s.'; exit 1

ai-enable: ## Provision the relay installation, enable AI, and sync Django (waits for the relay + backend).
	@bash deploy/enable-local-ai.sh

dev-ai: postgres redis postgres-ready relay-migrate backend-dev-migrate frontend-install ## Run the full AI stack (Postgres, Redis, relay, Django, Flutter) and enable AI.
	$(MAKE) -j4 relay-run backend-run frontend-web ai-enable

ai-enable-remote: ## Unlock AI + image search for this dev installation on the REMOTE relay (needs RELAY_REMOTE_ADMIN_TOKEN).
	@RELAY_REMOTE_HOST="$(RELAY_REMOTE_HOST)" \
		RELAY_REMOTE_ADMIN_TOKEN="$(RELAY_REMOTE_ADMIN_TOKEN)" \
		bash deploy/enable-remote-ai.sh

dev-remote: postgres redis postgres-ready backend-dev-migrate frontend-install ## Run Django + connector + Flutter against the REMOTE relay (no local relay; backend self-enrolls on first run).
	@$(PYTHON) -c "import secrets; print(secrets.token_hex(24))" > "$(RELAY_REMOTE_TOKEN_FILE)"
	$(MAKE) -j4 backend-run-remote frontend-web relay-connector-remote ai-enable-remote

clean: ## Remove generated local caches and build output.
	find "$(BACKEND_DIR)" -type d -name __pycache__ -prune -exec rm -rf {} +
	rm -rf "$(VENV)/.installed" "$(FRONTEND_DIR)/build" "$(FRONTEND_DIR)/.dart_tool" "$(GO_CACHE)" "$(GO_MOD_CACHE)"

frontend-perf-sweep: frontend-install ## Hermetic frontend performance sweep (structural frame costs, replayed fixtures). PERF_SURFACES=a,b narrows it.
	cd "$(FRONTEND_DIR)" && $(FLUTTER) test test/perf/perf_sweep_test.dart

frontend-perf-record: ## Record perf-sweep fixtures against the running backend: make frontend-perf-record AREA=<name> [SURFACES=a,b]
	cd "$(FRONTEND_DIR)" && tool/perf_record.sh "$(AREA)" "$(SURFACES)"

frontend-perf-profile: frontend-install ## Profile-build frontend sweep on macOS: real build/raster ms per screen (replays fixtures, no backend).
	cd "$(FRONTEND_DIR)" && $(FLUTTER) run -d macos --profile -t lib/dev/perf_sweep.dart --dart-define=PERF_FIXTURE_DIR="$$PWD/test/perf/fixtures" --dart-define=PERF_OUT="$$PWD/build/perf_profile" --dart-define=PERF_SURFACES="$(SURFACES)"

.PHONY: camera-wedge-lab
camera-wedge-lab: ## Serve the USB-camera-as-barcode-wedge measurement lab (http://localhost:8099).
	cd tools/camera-wedge-lab && python3 serve.py 8099

.PHONY: qareeb-capture-setup qareeb-capture qareeb-capture-auth qareeb-analyze
qareeb-capture-setup: ## Install mitmproxy (needed once) for capturing the Qareeb iPhone app.
	brew install mitmproxy
qareeb-capture: ## Capture the LOGGED-IN Qareeb app surface (Flutter → WireGuard mode; see tools/qareeb-capture).
	cd tools/qareeb-capture && ./run.sh session
qareeb-capture-auth: ## Capture the Qareeb login / request-OTP / verify-OTP flow.
	cd tools/qareeb-capture && ./run.sh auth
qareeb-analyze: ## Turn the newest Qareeb .flows capture into a redacted Markdown contract. HOST=qareeb narrows it.
	cd tools/qareeb-capture && python3 analyze_flows.py $$(ls -t captures/*.flows 2>/dev/null | head -1) $${HOST:+--host $(HOST)}
