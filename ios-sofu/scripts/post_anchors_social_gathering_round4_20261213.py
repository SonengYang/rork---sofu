#!/usr/bin/env python3
"""把社交聚会批第四轮 4 条锚点 POST 到线上锚点表，再 GET 核对与内置文件一致。密钥只从环境取，不打印。"""
import json, subprocess, urllib.request

BASE = "https://sofu-outfit.rork.app/v1/anchors"
BUNDLED = "ios-sofu/Sofu/Resources/anchors.json"
NEW = "ios-sofu/scripts/anchors_social_gathering_round4_20261213.json"

out = subprocess.run(["rork", "env", "get", "ANCHORS_ADMIN_KEY", "--reveal"],
                     capture_output=True, text=True, check=True).stdout.strip().splitlines()
key = out[-1].split("=", 1)[-1].strip()
assert key, "ANCHORS_ADMIN_KEY 为空"

new_items = json.load(open(NEW, encoding="utf-8"))
assert len(new_items) == 4
req = urllib.request.Request(BASE, data=json.dumps(new_items, ensure_ascii=False).encode(),
                             headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json",
                                      "User-Agent": "curl/8.5.0"},
                             method="POST")
print("POST:", urllib.request.urlopen(req, timeout=60).read().decode())

get_req = urllib.request.Request(BASE, headers={"User-Agent": "curl/8.5.0"})
online = json.loads(urllib.request.urlopen(get_req, timeout=60).read().decode())
bundled = json.load(open(BUNDLED, encoding="utf-8"))
print("online:", len(online), "bundled:", len(bundled))
print("same:", online == bundled)
print("first176 last:", online[175]["id"], "| last:", online[-1]["id"])
assert online == bundled, "线上与内置文件不一致"
assert len(online) == 180
print("OK")
