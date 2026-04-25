# Home Assistant + Ollama Package Detection

## Goal
Use a Home Assistant camera snapshot to detect if packages are present on the porch, using a vision model served locally by Ollama on a MacBook Pro M1 Max 64GB.

---

## Architecture

```
HA Camera Snapshot → pyscript/AppDaemon → Caddy (auth proxy) → Ollama (localhost) → response → HA automation
```

---

## Model Recommendations

| Model | Size | Notes |
|---|---|---|
| `qwen2.5vl:7b` | 7B | Best choice — strong spatial/object reasoning, great for presence detection |
| `qwen2.5vl:3b` | 3B | Faster, less accurate |
| `qwen2.5vl:72b` | 72B | High accuracy, M1 Max 64GB can flirt with it |
| `moondream2` | ~2B | Tiny, fast, good for binary yes/no tasks |
| `llava:7b` | 7B | Classic, well-documented |
| `llama3.2-vision` | 11B | Meta native multimodal, solid general purpose |

**Recommendation:** Start with `qwen2.5vl:7b`, benchmark `moondream2` for speed.

```bash
ollama pull qwen2.5vl:7b
ollama pull moondream2
```

---

## Step 1: Lock Down Ollama to Localhost

```bash
OLLAMA_HOST=127.0.0.1:11434 ollama serve
```

Ollama never touches the network directly.

---

## Step 2: Install and Configure Caddy as Auth Proxy

```bash
brew install caddy
brew services start caddy
```

### Caddyfile (`/usr/local/etc/Caddyfile`)

```
:8080 {
    @allowed {
        remote_ip 192.168.1.x   # replace with your HA instance IP
        header X-API-Key "your-secret-key-here"
    }

    handle @allowed {
        reverse_proxy localhost:11434
    }

    respond 403
}
```

- Double-gated: wrong IP = 403 before key is even checked
- Ollama stays localhost-only
- Optional: add `tls internal` for self-signed TLS in one line

---

## Step 3: HA Side — pyscript or AppDaemon

### Snapshot + API call (Python)

```python
import base64, requests

# Load snapshot saved by HA
with open("/config/www/snapshot.jpg", "rb") as f:
    img_b64 = base64.b64encode(f.read()).decode()

response = requests.post(
    "http://192.168.1.x:8080/api/generate",  # Caddy port
    headers={"X-API-Key": "your-secret-key-here"},
    json={
        "model": "qwen2.5vl:7b",
        "prompt": "Is there a package or box on the porch? Answer only yes or no.",
        "images": [img_b64],
        "stream": False
    }
)

result = response.json()["response"].strip().lower()
# result will be something like "yes" or "no"
```

### Tips
- Parse loosely — model may say "yes, there is a package" not just "yes"
- Debounce/rate-limit triggers so you're not hammering the model constantly
- Low-res or night shots will hurt accuracy — check your camera snapshot quality

---

## Step 4: Wire into HA Automation

- Trigger: camera motion, time interval, or manual
- Action: call pyscript function → get result → conditionally fire notification or other automation
- Consider a `input_boolean.package_present` helper to track state across automations

---

## TODO / Next Steps

- [ ] Pull and test models: `qwen2.5vl:7b` and `moondream2`
- [ ] Test Ollama vision API locally with a sample porch image
- [ ] Set up Caddy with your HA IP and a strong API key
- [ ] Install pyscript in HA (HACS)
- [ ] Write and test the snapshot → inference function
- [ ] Build the HA automation around the result
- [ ] Tune prompt for accuracy on your specific camera angle
