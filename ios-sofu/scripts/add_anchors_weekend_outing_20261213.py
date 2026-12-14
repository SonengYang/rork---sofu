#!/usr/bin/env python3
"""周末出游批 44 条（用户 looks 格式）→ 现有 v1 锚点格式，追加到两处 anchors.json。

口径（用户 12-13 定）：
- id 前缀 anchor_wo_（look_id 与 casual_daily 批重复）。
- 正式度逐套定 2/3/4（见 LEVEL2/LEVEL4，其余为 3），存 formalityLevel，formality 词同步。
- 男款/通用款单品完全相同的组照导；推荐不同身由引擎两套拉开差距保证（导入后核对）。
- CF_F_02 的 mix_compatible 原稿截断，只收到 korean_minimal；只存这一个，不补猜后面的。
- tips 留空。只追加不存在的 id；旧 120 条逐字不动（断言总数 164）。
"""
import json, pathlib

FRONT = "ios-sofu/scripts/anchors_weekend_outing_front_raw_20261213.jsonc"
BACK = "ios-sofu/scripts/anchors_weekend_outing_raw_20261213.jsonc"
BUNDLED = "ios-sofu/Sofu/Resources/anchors.json"
WEB = "web-sofu-api/anchors.json"
NEWOUT = "ios-sofu/scripts/anchors_weekend_outing_20261213.json"

LEVEL2 = {"KM_M_01","KM_U_01","CB_M_01","CB_M_02","CB_U_01","CB_U_02",
          "JR_M_01","JR_U_01","MORI_F_01","MORI_F_02","MORI_M_01","MORI_M_02","MORI_U_01","MORI_U_02",
          "CF_U_02","UM_F_02","AF_F_01","AF_F_02","AF_M_01","AF_M_02","AF_U_01","AF_U_02",
          "VT_M_02","VT_U_02"}
LEVEL4 = {"CF_M_02"}
WORD = {2: "organic", 3: "smart_casual", 4: "formal"}

CATEGORY = {
    "korean_minimal": "韩系极简",
    "cityboy": "日系Cityboy",
    "japanese_retro": "日系复古",
    "mori": "森系",
    "cleanfit": "Cleanfit",
    "unisex_minimal": "无性别极简",
    "athflow": "运动优雅",
    "vintage": "复古",
}
def norm_style(s):
    s = str(s).strip()
    return {"cityboy": "japanese_cityboy", "mori": "japanese_mori", "british": "british_classic"}.get(s, s)

COLOURS = ["奶杏","浅卡其","海军蓝","橄榄绿","薄荷绿","棕咖","深咖","墨绿","米黄","藏青","蓝灰","炭灰","水洗蓝","亮蓝","红棕","亮绿","红黑","黑灰","灰黑","深棕","米白","米色","焦糖","灰褐","灰绿","雾蓝","灰白","浅绿","浅蓝","军绿","藏蓝","银灰","深灰","酒红","驼色","燕麦","浅灰","深蓝","大地色","卡其","白色","黑色","灰色","棕色","蓝色","绿色","粉色","黄色","白","黑","棕","蓝","灰","银","红","绿","粉","黄","米","咖","金"]
FITWORDS = ["oversize","Oversize","微宽松","宽松","修身","紧身","合身"]

def split_item(text):
    text = text.strip()
    colour, rest = "", text
    for c in COLOURS:
        if text.startswith(c):
            colour, rest = c, text[len(c):]
            if rest.startswith("色") and not c.endswith("色"):
                rest = rest[1:]
            break
    fits = []
    for w in FITWORDS:
        while w in rest:
            fits.append(w); rest = rest.replace(w, "", 1)
    return rest.strip(), colour, "".join(fits)

def slot(name, text):
    typ, colour, fit = split_item(text)
    return {"slot": name, "type": typ, "color": colour, "fit": fit}

def load_front():
    txt = pathlib.Path(FRONT).read_text(encoding="utf-8")
    fixed = txt[:txt.rfind('"mix_compatible": ["korean_minimal')] + '"mix_compatible": ["korean_minimal"]\n }\n ]\n}'
    lines = [l for l in fixed.splitlines() if not l.lstrip().startswith("//")]
    doc = json.loads("\n".join(lines))
    assert doc["scene"] == "weekend_outing" and doc["formality_range"] == [2, 4], (doc.get("scene"), doc.get("formality_range"))
    return doc["looks"]

def load_back():
    lines = [l for l in pathlib.Path(BACK).read_text(encoding="utf-8").splitlines() if not l.lstrip().startswith("//")]
    txt = "\n".join(lines).strip()
    inner = txt[:-len("]\n}")] if txt.endswith("]\n}") else txt
    return json.loads('{"looks":[' + inner.rstrip().rstrip(",") + ']}')["looks"]

def main():
    looks = load_front() + load_back()
    assert len(looks) == 44, len(looks)
    assert len({l["look_id"] for l in looks}) == 44
    new = []
    for lk in looks:
        lid = lk["look_id"]
        level = 2 if lid in LEVEL2 else (4 if lid in LEVEL4 else 3)
        style_id = norm_style(lk["style"])
        it = lk["items"]
        slots = []
        if it.get("top"): slots.append(slot("top", it["top"]))
        if it.get("bottom"): slots.append(slot("bottom", it["bottom"]))
        if it.get("outerwear"): slots.append(slot("outer", it["outerwear"]))
        if it.get("shoes"): slots.append(slot("shoes", it["shoes"]))
        if it.get("bag"): slots.append(slot("accessory", it["bag"]))
        socks = []
        for acc in it.get("accessories") or []:
            if "袜" in acc: socks.append(acc)
            else: slots.append(slot("accessory", acc))
        kinds = [s["slot"] for s in slots]
        assert "top" in kinds and "bottom" in kinds and "shoes" in kinds, (lid, slots)
        params = {
            "formality": WORD[level],
            "formalityLevel": str(level),
            "styleId": style_id,
            "fitType": lk["fit_type"],
            "palette": "、".join(lk["color_palette"]),
            "keywords": "、".join(lk["keywords"]),
            "mixCompatible": ",".join(norm_style(s) for s in lk["mix_compatible"]),
            "colorStrategy": "low_saturation",
        }
        if any("棉麻" in v or "针织" in v for v in it.values() if isinstance(v, str)):
            params["materialTendency"] = "natural"
        if socks:
            params["sockTip"] = "、".join(socks)
        new.append({
            "id": "anchor_wo_" + lid.lower(),
            "anchorHash": f"{style_id}_{lk['gender']}_wo_{lid.lower()}",
            "gender": lk["gender"],
            "category": CATEGORY[lk["style"].strip()],
            "scene": ["出游", "休闲"],
            "bodyType": lk["suitable_body"],
            "designParams": params,
            "slots": slots,
            "tips": "",
        })
        print(lid, "正式度", level, style_id)

    targets = {}
    for path in (BUNDLED, WEB):
        targets[path] = json.load(open(path, encoding="utf-8"))
    base = targets[BUNDLED]
    assert targets[WEB] == base, "两处 anchors.json 不一致，先停"
    have = {a["id"] for a in base}
    assert len(have) == len(base) == 120, len(base)
    add = [a for a in new if a["id"] not in have]
    print(f"新增 {len(add)} 条（已有 {len(have)}）")
    assert len(add) == 44
    merged = base + add
    assert len(merged) == 164
    for path in (BUNDLED, WEB):
        with open(path, "w", encoding="utf-8") as f:
            json.dump(merged, f, ensure_ascii=False, indent=2)
            f.write("\n")
    with open(NEWOUT, "w", encoding="utf-8") as f:
        json.dump(add, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print("两处文件已追加，新增条目写入", NEWOUT)

if __name__ == "__main__":
    main()
