#!/usr/bin/env python3
"""日常休闲批 48 条（用户 looks 格式）→ 现有 v1 锚点格式，追加到两处 anchors.json。

口径（用户 12-13 定）：
- 正式度逐套定 1/2/3（见 LEVEL 表），存设计参数 formalityLevel，formality 词同步。
- JR_M_01 原稿不改：灯芯绒短外套进 outer 槽，引擎配内搭。
- 配饰里的袜子不进槽位，转存设计参数 sockTip（穿搭细节建议由现有袜子规则出）。
- tips 留空：【穿搭技巧】只用技巧库命中条。
- id 归一：cityboy→japanese_cityboy、mori→japanese_mori（styleId 与 mixCompatible 都归一）。
只追加不存在的 id；旧条目逐字不动。
"""
import json, re, sys

RAW = "ios-sofu/scripts/anchors_casual_daily_raw_20261213.jsonc"
BUNDLED = "ios-sofu/Sofu/Resources/anchors.json"
WEB = "web-sofu-api/anchors.json"
NEWOUT = "ios-sofu/scripts/anchors_casual_daily_20261213.json"

LEVEL1 = {"KM_F_01","KM_U_01","CB_F_01","CB_U_01","UM_F_02","UM_M_02","UM_U_02",
          "AF_F_01","AF_F_02","AF_M_01","AF_M_02","AF_U_01","AF_U_02"}
LEVEL3 = {"KM_F_02","KM_M_02","JR_M_01","JR_M_02","CF_F_02","CF_M_02","VT_F_01","VT_M_02","VT_U_02"}
WORD = {1: "relaxed", 2: "organic", 3: "smart_casual"}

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
    s = s.strip()
    return {"cityboy": "japanese_cityboy", "mori": "japanese_mori"}.get(s, s)

# 拆单品串：开头颜色词 + 合身程度词，余下是类型（配合引擎 AnchorParser 的重组方式）。
COLOURS = ["浅卡其","海军蓝","橄榄绿","薄荷绿","棕咖","深咖","墨绿","米黄","藏青","蓝灰","炭灰","水洗蓝","亮蓝","红棕","亮绿","红黑","黑灰","灰黑","深棕","米白","米色","焦糖","灰褐","灰绿","雾蓝","灰白","浅绿","浅蓝","军绿","藏蓝","银灰","深灰","酒红","驼色","燕麦","浅灰","深蓝","大地色","卡其","白色","黑色","灰色","棕色","蓝色","绿色","粉色","黄色","白","黑","棕","蓝","灰","银","红","绿","粉","黄","米","咖","金"]
FITWORDS = ["微宽松","oversize","Oversize","宽松","修身","紧身","合身"]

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

def main():
    txt = "\n".join(l for l in open(RAW, encoding="utf-8") if not l.lstrip().startswith("//"))
    doc = json.loads(txt)
    looks = doc["looks"]
    assert doc["scene"] == "casual_daily" and doc["formality_range"] == [1, 3], doc.get("scene")
    assert len(looks) == 48, len(looks)

    new = []
    for lk in looks:
        lid = lk["look_id"]
        level = 1 if lid in LEVEL1 else (3 if lid in LEVEL3 else 2)
        style_id = norm_style(lk["style"])
        it = lk["items"]
        slots = []
        if lid == "JR_M_01":
            slots.append(slot("outer", it["top"]))  # 用户定：当外套，引擎配内搭
        elif it.get("top"):
            slots.append(slot("top", it["top"]))
        if it.get("bottom"):
            slots.append(slot("bottom", it["bottom"]))
        if it.get("outerwear"):
            slots.append(slot("outer", it["outerwear"]))
        if it.get("shoes"):
            slots.append(slot("shoes", it["shoes"]))
        if it.get("bag"):
            slots.append(slot("accessory", it["bag"]))  # 旧锚点的包也写在配饰槽
        socks = []
        for acc in it.get("accessories") or []:
            if "袜" in acc:
                socks.append(acc)
            else:
                slots.append(slot("accessory", acc))
        kinds = [s["slot"] for s in slots]
        has_main = ("top" in kinds) or ("outer" in kinds and lid == "JR_M_01")
        assert has_main and ("bottom" in kinds or lid == "MORI_F_02") and "shoes" in kinds, (lid, slots)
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
            "anchorHash": f"{style_id}_{lk['gender']}_{lid.lower()}",
            "gender": lk["gender"],
            "category": CATEGORY[lk["style"].strip()],
            "scene": ["日常", "休闲"],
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
    assert len(have) == len(base)
    add = [a for a in new if a["id"] not in have]
    print(f"新增 {len(add)} 条（已有 {len(have)}）")
    assert len(base) + len(add) == 120, len(base) + len(add)
    merged = base + add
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
