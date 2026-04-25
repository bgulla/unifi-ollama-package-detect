# ollama-package-detect

Detects packages on your porch using a Home Assistant camera snapshot and a local Ollama vision model running on a Mac.

```
HA camera → pyscript → Ollama (Mac) → input_boolean.package_present → notification
```

---

## Mac setup

### 1. Pull models

```bash
make pull-models   # pulls qwen2.5vl:7b and moondream2
```

### 2. Start Ollama

```bash
make serve-open    # LAN-exposed, no auth — required while testing without Caddy
make serve         # localhost-only — use once Caddy is in front (production)
```

Check which IP your Mac is on:

```bash
make status
```

Update `MAC_IP` in the Makefile if it differs from the default.

---

## CLI testing (no Home Assistant needed)

```bash
# default image (snapshot.jpg), default model + prompt
make test-detect

# custom image
make test-detect IMAGE=./screenshot2.png

# override model or prompt
make test-detect IMAGE=./snapshot.jpg MODEL=moondream2
make test-detect IMAGE=./snapshot.jpg PROMPT="Is there a person at the door? Yes or no."
```

Output:

```
>> model : qwen2.5vl:7b
>> image : snapshot.jpg
>> url   : http://10.0.1.88:11434/api/generate
---
raw     : No
verdict : NO — no package
time    : 3.2s
```

Iterate on the prompt here until results are reliable before wiring into HA.

---

## Home Assistant setup

### 1. Create snapshot directory

SSH into your HA host and run:

```bash
mkdir -p /config/www/snapshots
```

### 2. Add helper and binary sensor (`configuration.yaml`)

```yaml
input_boolean:
  package_present:
    name: Package on Porch
    icon: mdi:package-variant

binary_sensor:
  - platform: template
    sensors:
      package_on_porch:
        friendly_name: Package on Porch
        value_template: "{{ is_state('input_boolean.package_present', 'on') }}"
        device_class: occupancy
```

Reload configuration after saving.

### 3. Install pyscript

1. Install [pyscript](https://github.com/custom-components/pyscript) via HACS
2. Go to **Settings → Devices & Services → Add Integration → Pyscript Python scripting**
3. Enable **Allow All Imports**

### 4. Deploy the script

Copy `pyscript/package_detect.py` to `/config/pyscript/package_detect.py` on your HA host.

Verify the constants at the top of the file match your environment:

```python
OLLAMA_URL    = "http://10.0.1.88:11434/api/generate"   # Mac's LAN IP:port
MODEL         = "qwen2.5vl:7b"
SNAPSHOT_PATH = "/config/www/snapshots/porch.jpg"
```

Reload pyscript: **Developer Tools → YAML → Pyscript Python scripting → Reload**

Test it manually before enabling the automation: **Developer Tools → Actions → `pyscript.detect_package` → Perform Action**

Check **Settings → System → Logs** and filter for `package_detect` to see the raw model response.

### 5. Automation

Add via **Settings → Automations → Create Automation → Edit in YAML** (no top-level `automation:` wrapper in that editor):

```yaml
alias: Porch Package Check
triggers:
  - trigger: time_pattern
    minutes: /5
conditions:
  - condition: sun
    after: sunrise
    after_offset: "00:30:00"
    before: sunset
    before_offset: "-00:30:00"
actions:
  - action: pyscript.detect_package
```

### 6. Notification (optional)

```yaml
alias: Notify on package detected
triggers:
  - trigger: state
    entity_id: input_boolean.package_present
    to: "on"
actions:
  - action: notify.mobile_app_your_phone
    data:
      title: Doorbell Camera
      message: Package detected on the porch
```

---

## Production: lock down with Caddy (optional)

By default Ollama is exposed on the LAN with no auth. To restrict access:

```bash
make install-caddy
make caddy-start
```

Edit `/usr/local/etc/Caddyfile`:

```
:8080 {
    @allowed {
        remote_ip 10.0.1.177   # HA IP
        header X-API-Key "your-secret-key-here"
    }
    handle @allowed {
        reverse_proxy localhost:11434
    }
    respond 403
}
```

Then:
- Switch to `make serve` (localhost-only Ollama)
- Update `OLLAMA_URL` in `pyscript/package_detect.py` to `http://10.0.1.88:8080/api/generate`
- Set `API_KEY` in the script to match the Caddyfile
- Run `make caddy-reload`
