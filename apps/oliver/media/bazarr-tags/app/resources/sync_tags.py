import json
import os
import urllib.request

RADARR = "http://radarr.media.svc.cluster.local:7878"
SONARR = "http://sonarr.media.svc.cluster.local:8989"


def api(base, key, method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(
        base + path,
        data=data,
        method=method,
        headers={"X-Api-Key": key, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        payload = response.read()
        return json.loads(payload) if payload else None


def ensure_tags(base, key):
    existing = {tag["label"]: tag["id"] for tag in api(base, key, "GET", "/api/v3/tag")}
    for label in ("subs-en", "no-subs"):
        if label not in existing:
            existing[label] = api(base, key, "POST", "/api/v3/tag", {"label": label})["id"]
    return existing


def sync_media(base, key, item_path, tag_ids):
    for item in api(base, key, "GET", item_path):
        language = (item.get("originalLanguage") or {}).get("name")
        skip = language == "French"
        keep = tag_ids["no-subs"] if skip else tag_ids["subs-en"]
        drop = tag_ids["subs-en"] if skip else tag_ids["no-subs"]
        current = set(item.get("tags") or [])
        wanted = (current - {drop}) | {keep}
        if wanted == current:
            continue
        item["tags"] = sorted(wanted)
        api(base, key, "PUT", f"{item_path}/{item['id']}", item)
        print(f"{item['title']}: {language} -> {'no-subs' if skip else 'subs-en'}", flush=True)


for base, key_name in ((RADARR, "RADARR_API_KEY"), (SONARR, "SONARR_API_KEY")):
    key = os.environ[key_name]
    tag_ids = ensure_tags(base, key)
    sync_media(base, key, "/api/v3/movie" if base == RADARR else "/api/v3/series", tag_ids)
