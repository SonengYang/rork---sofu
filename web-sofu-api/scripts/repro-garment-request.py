"""复刻 iOS 端 GarmentRecognizer.recognize 的网关请求，用于诊断识别失败。
用法：rork env run -- python3 web-sofu-api/scripts/repro-garment-request.py
密钥从环境变量读取，绝不打印。
"""
import json, base64, urllib.request, urllib.error, os, sys

IMG = os.path.join(os.path.dirname(__file__), "..", "..", "ios-sofu", "Sofu", "Assets.xcassets", "item_coat_black.imageset", "item_coat_black.png")

KINDS = ["羽绒服","棉服","大衣","风衣","西装外套","夹克","棒球衫","拉链卫衣","开衫","马甲","卫衣","毛衣","毛衫","衬衫","Polo 衫","长袖 T 恤","短袖","背心吊带","牛仔裤","西裤","休闲裤","运动裤","短裤","打底裤","连体裤","连衣裙","半身裙","短裙","长裙","运动鞋","板鞋帆布鞋","皮鞋","靴子","高跟鞋","平底鞋","凉鞋拖鞋","托特包","斜挎包","单肩包","手提包","双肩包","手拿包","腰包胸包"]
TAGS = ["white","sneakers","stiletto","shorts","hoodie","onepiece","short","long","boots","lowheel","belt","tie","scarf","watch","hat","jewelry","glasses","ripped","highwaist"]

taste = {
    "type": "object", "additionalProperties": False,
    "required": ["silhouette","formality","ornament","energy","color","texture","culture","era"],
    "properties": {
        "silhouette": {"type": "number"}, "formality": {"type": "number"},
        "ornament": {"type": "number"}, "energy": {"type": "number"},
        "color": {"type": "string", "enum": ["achromatic","earth","soft","bright"]},
        "texture": {"type": "string", "enum": ["refined","natural","worn","tech"]},
        "culture": {"type": "string", "enum": ["western","eastasian","chinese","street"]},
        "era": {"type": "string", "enum": ["classic","contemporary","vintage","y2k"]},
    },
}

props = {
    "name": {"type": "string"},
    "kind": {"type": "string"},
    "slot": {"type": "string", "enum": ["top","bottom","outer","shoes","bag","acc"]},
    "colorName": {"type": "string"}, "colorHex": {"type": "string"},
    "tone": {"type": "string", "enum": ["warm","cool","neutral"]},
    "isAccent": {"type": "boolean"},
    "tags": {"type": "array", "items": {"type": "string", "enum": TAGS}},
    "formality": {"type": "integer"}, "minTemp": {"type": "integer"}, "maxTemp": {"type": "integer"},
    "line": {"type": "string", "enum": ["women","men","unisex"]},
    "fit": {"type": "string", "enum": ["slim","regular","loose"]},
    "thickness": {"type": "string", "enum": ["轻薄","适中","厚实"]},
    "warmth": {"type": "integer", "enum": [1,2,3,4,5]},
    "taste": taste,
    "isClothing": {"type": "boolean"}, "styleName": {"type": "string"},
    "priceTier": {"type": "string", "enum": ["平价","中档","轻奢","奢侈"]},
    "brand": {"type": "string"},
    "fabric": {"type": "string"}, "collar": {"type": "string"}, "sleeve": {"type": "string"},
    "seasons": {"type": "string"}, "occasions": {"type": "string"}, "colorHex2": {"type": "string"},
    "uncertain": {"type": "array", "items": {
        "type": "object", "additionalProperties": False,
        "required": ["field","options"],
        "properties": {
            "field": {"type": "string", "enum": ["slot","colorName","styleName","fit","priceTier"]},
            "options": {"type": "array", "items": {"type": "string"}},
        }}},
}

extra = ["fabric","collar","sleeve","seasons","occasions","colorHex2"]
required = ["isClothing","styleName","priceTier","brand","uncertain"] + extra + \
           ["name","slot","kind","colorName","colorHex","tone","isAccent","tags",
            "formality","minTemp","maxTemp","line","fit","thickness","warmth","taste"]
schema = {"type": "object", "additionalProperties": False, "required": required, "properties": props}

def call(model, fallbacks):
    b64 = base64.b64encode(open(IMG, "rb").read()).decode()
    body = {
        "model": model, "max_tokens": 1000, "temperature": 0,
        "providerOptions": {"gateway": {"models": [model] + [f for f in fallbacks if f != model]}},
        "response_format": {"type": "json_schema", "json_schema": {"name": "garment", "strict": True, "schema": schema}},
        "messages": [{"role": "user", "content": [
            {"type": "text", "text": "照片里是一件单品。返回 JSON，isClothing 判断照片里有没有衣物。"},
            {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + b64}},
        ]}],
    }
    req = urllib.request.Request(
        "https://toolkit.rork.com/v2/vercel/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json",
                 "Authorization": "Bearer " + os.environ["EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY"],
                 "idempotency-key": "diag-repro-001"},
        method="POST")
    try:
        with urllib.request.urlopen(req, timeout=90) as r:
            data = r.read().decode()
            print(f"[{model}] HTTP {r.status}")
            print(data[:300])
    except urllib.error.HTTPError as e:
        print(f"[{model}] HTTP {e.code}")
        print(e.read().decode()[:500])
    except Exception as e:
        print(f"[{model}] {type(e).__name__}: {e}")

call("google/gemini-3.5-flash-lite", ["google/gemini-3.1-flash-lite"])
