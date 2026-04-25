import aiohttp, base64, json, pathlib

OLLAMA_URL    = "http://10.0.1.88:11434/api/generate"
API_KEY       = None
MODEL         = "qwen2.5vl:7b"
PROMPT        = "Is there a package or box on the porch? Answer only yes or no."
SNAPSHOT_PATH = "/config/www/snapshots/porch.jpg"


@service
def detect_package(camera_entity="camera.g4_doorbell_pro_package_camera", model=None, prompt=None):
    use_model  = model  or MODEL
    use_prompt = prompt or PROMPT

    camera.snapshot(entity_id=camera_entity, filename=SNAPSHOT_PATH)
    task.sleep(1)

    img_b64 = base64.b64encode(pathlib.Path(SNAPSHOT_PATH).read_bytes()).decode()

    headers = {"Content-Type": "application/json"}
    if API_KEY:
        headers["X-API-Key"] = API_KEY

    payload = {"model": use_model, "prompt": use_prompt, "images": [img_b64], "stream": False}

    session = aiohttp.ClientSession()
    r = await session.post(OLLAMA_URL, data=json.dumps(payload), headers=headers, timeout=aiohttp.ClientTimeout(total=60))
    resp = await r.json(content_type=None)
    await session.close()

    raw      = (resp.get("response") or "").strip().lower()
    detected = "yes" in raw

    log.info(f"package_detect: raw={raw!r} detected={detected}")

    if detected:
        input_boolean.turn_on(entity_id="input_boolean.package_present")
    else:
        input_boolean.turn_off(entity_id="input_boolean.package_present")
