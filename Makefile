MAC_IP      ?= 10.0.1.88
HA_IP       ?= 192.168.1.x
API_KEY     ?= your-secret-key-here
CADDY_PORT  ?= 8080
OLLAMA_PORT ?= 11434
CADDYFILE   ?= /usr/local/etc/Caddyfile
IMAGE       ?= snapshot.jpg
MODEL       ?= qwen2.5vl:7b
PROMPT      ?= Is there a package or box on the porch? Answer only yes or no.

.PHONY: help pull-models serve serve-open status \
        test-ollama test-direct test-detect \
        install-caddy caddy-start caddy-stop caddy-reload test-proxy

help:
	@echo "Targets:"
	@echo "  pull-models     Pull recommended vision models"
	@echo "  serve           Start Ollama bound to localhost only (production)"
	@echo "  serve-open      Start Ollama bound to LAN — no auth, testing only"
	@echo "  status          Show Ollama process status"
	@echo "  test-ollama     Ping Ollama (localhost)"
	@echo "  test-direct     Ping Ollama from LAN IP — use with serve-open"
	@echo "  test-detect     Run package detection against a local image (no HA needed)"
	@echo ""
	@echo "Variables (override on CLI):"
	@echo "  IMAGE=$(IMAGE)"
	@echo "  MODEL=$(MODEL)"
	@echo "  PROMPT=$(PROMPT)"
	@echo "  MAC_IP=$(MAC_IP)"

# --- Models ---

pull-models:
	ollama pull qwen2.5vl:7b
	ollama pull moondream2

# --- Ollama ---

_show-ips:
	@echo "Local IPs (10.0.x.x):"; \
	ifconfig | awk '/^[a-z]/ { iface=$$1 } /inet 10\.0\./ { \
		ip=$$2; \
		if (iface ~ /^en0/) label="WiFi"; \
		else if (iface ~ /^en[0-9]/) label="Ethernet"; \
		else label=iface; \
		print "  " label "\t" ip \
	}'

serve: _show-ips
	@pkill ollama 2>/dev/null || true
	OLLAMA_HOST=127.0.0.1:$(OLLAMA_PORT) ollama serve

# WARNING: exposes Ollama on your LAN with no authentication — testing only
serve-open: _show-ips
	@echo "WARNING: Ollama will be reachable by all devices on your LAN — no auth"
	@pkill ollama 2>/dev/null || true
	OLLAMA_HOST=0.0.0.0:$(OLLAMA_PORT) ollama serve

# --- Connectivity ---

test-ollama:
	curl -sf http://127.0.0.1:$(OLLAMA_PORT)/api/tags | python3 -m json.tool

test-direct:
	curl -sf http://$(MAC_IP):$(OLLAMA_PORT)/api/tags | python3 -m json.tool

# --- Detection ---

test-detect:
	@echo ">> model : $(MODEL)"
	@echo ">> image : $(IMAGE)"
	@echo ">> url   : http://$(MAC_IP):$(OLLAMA_PORT)/api/generate"
	@echo "---"
	@TMP=$$(mktemp -t ollama-req); \
	python3 -c 'import base64,json,sys; sys.stdout.write(json.dumps({"model":sys.argv[1],"prompt":sys.argv[2],"images":[base64.b64encode(open(sys.argv[3],"rb").read()).decode()],"stream":False}))' \
		"$(MODEL)" "$(PROMPT)" "$(IMAGE)" > $$TMP; \
	curl -sf -X POST -H "Content-Type: application/json" --data-binary @$$TMP \
		http://$(MAC_IP):$(OLLAMA_PORT)/api/generate \
	| python3 -c 'import json,sys; d=json.load(sys.stdin); raw=d["response"].strip(); print("raw     :", raw); print("verdict :", "YES — package detected" if "yes" in raw.lower() else "NO — no package"); print("time    : {:.1f}s".format(d.get("eval_duration",0)/1e9))'; \
	rm -f $$TMP

# --- Status ---

status:
	@echo "=== Ollama ===" && \
		(curl -sf http://127.0.0.1:$(OLLAMA_PORT)/api/tags > /dev/null && echo "  running") || echo "  not running"

# --- Caddy (optional, for production auth) ---

install-caddy:
	brew install caddy

caddy-start:
	brew services start caddy

caddy-stop:
	brew services stop caddy

caddy-reload:
	brew services restart caddy

test-proxy:
	curl -sf \
		-H "X-API-Key: $(API_KEY)" \
		http://$(MAC_IP):$(CADDY_PORT)/api/tags \
	| python3 -m json.tool
