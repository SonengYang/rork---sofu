#!/usr/bin/env python3
"""社交聚会批 12 条（用户 looks 格式，三轮原文）→ 现有 v1 锚点格式，追加到两处 anchors.json。

口径（沿用 casual_daily / weekend_outing）：
- id 前缀 anchor_sg_。
- 正式度社交聚会档 [4,6]：逐套定 4/5/6，存 formalityLevel；formality 词记 formal（引擎上限按 4 算）。
- outerwear 进 outer 槽；bag 和 accessories 进 accessory 槽；袜子转 sockTip（本批无袜子）。
- tips 留空。只追加不存在的 id；旧 164 条逐字不动（断言总数 176）。
"""
import json, pathlib

RAWS = [
    "ios-sofu/scripts/anchors_social_gathering_round1_raw_20261213.jsonc",
    "ios-sofu/scripts/anchors_social_gathering_round2_raw_20261213.jsonc",
    "ios-sofu/scripts/anchors_social_gathering_round3_raw_20261213.jsonc",
]
BUNDLED = "ios-sofu/Sofu/Resources/anchors.json"
WEB = "web-sofu-api/anchors.json"
NEWOUT = "ios-sofu/scripts/anchors_social_gathering_20261213.json"

LEVEL = {
    "SG_FC_F_01": 5, "SG_KR_F_01": 4, "SG_KM_M_01": 5, "SG_VT_F_01": 4,
    "SG_UM_F_01": 4, "SG_JR_M_01": 4, "SG_FC_F_02": 5, "SG_CF_F_01": 5,
    "SG_KM_F_01": 4, "SG_QL_F_01": 6, "SG_VT_M_01": 4, "SG_KR_M_01": 4,
}
WORD = {4: "formal", 5: "formal", 6: "formal"}

CATEGORY = {
    "french_chic": "法式浪漫",
    "quiet_luxury": "老钱静奢",
    "korean_romantic": "韩系温柔",
    "korean_minimal": "韩系极简",
    "vintage": "复古",
    "unisex_minimal": "无性别极简",
    "japanese_retro": "日系复古",
    "cleanfit": "Cleanfit",
}
def norm_style(s):
    s = str(s).strip()
    return {"cityboy": "japanese_cityboy", "mori": "japanese_mori", "british": "british_classic"}.get(s, s)

COLOURS = ["深靛蓝","靛蓝","奶油白","象牙白","奶白","奶杏","裸色","浅驼","浅粉","灰蓝","灰白","深绿","浅卡其","海军蓝","橄榄绿","薄荷绿","棕咖","深咖","墨绿","米黄","藏青","蓝灰","炭灰","水洗蓝","亮蓝","红棕","亮绿","红黑","黑灰","灰黑","深棕","米白","米色","焦糖","灰褐","灰绿","雾蓝","浅绿","浅蓝","军绿","藏蓝","银灰","深灰","酒红","驼色","燕麦","浅灰","深蓝","大地色","卡其","白色","黑色","灰色","棕色","蓝色","绿色","粉色","黄色","白","黑","棕","蓝","灰","银","红","绿","粉","黄","米","咖","金"]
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

def load_raw(path):
    lines = [l for l in pathlib.Path(path).read_text(encoding="utf-8").splitlines() if not l.lstrip().startswith("//")]
    return json.loads("\n".join(lines))

def main():
    looks = []
    for p in RAWS:
        looks += load_raw(p)
    assert len(looks) == 12, len(looks)
    assert len({l["look_id"] for l in looks}) == 12
    new = []
    for lk in looks:
        lid = lk["look_id"]
        level = LEVEL[lid]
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
            "id": "anchor_" + lid.lower(),
            "anchorHash": f"{style_id}_{lk['gender']}_sg_{lid.lower()}",
            "gender": lk["gender"],
            "category": CATEGORY[lk["style"].strip()],
            "scene": ["聚会", "社交"],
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
    assert len(have) == len(base) == 164, len(base)
    add = [a for a in new if a["id"] not in have]
    print(f"新增 {len(add)} 条（已有 {len(have)}）")
    assert len(add) == 12
    merged = base + add
    assert len(merged) == 176
    assert merged[:164] == base, "旧 164 条被改动了"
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
