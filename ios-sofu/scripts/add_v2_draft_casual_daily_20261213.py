#!/usr/bin/env python3
"""把 casual_daily 48 条并进 v2 草稿，并把 casual_daily 正式度区间改成新稿的 [1,3]。幂等。"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
NEW = os.path.join(HERE, "anchors_casual_daily_20261213.json")
DRAFT = os.path.join(HERE, "anchors_v2_draft_20261213.json")
MAP = os.path.join(HERE, "scene_style_map_v2_draft_20261213.json")
SCRIPT = os.path.join(HERE, "draft_anchors_v2_20261213.py")

FAMILY = {
    "korean_minimal": "korean", "korean_sporty": "korean", "korean_romantic": "korean",
    "japanese_cityboy": "japanese", "japanese_mori": "japanese", "japanese_retro": "japanese",
    "french_chic": "western", "american_retro": "western", "british_classic": "western",
    "street": "western", "vintage": "western",
    "cleanfit": "minimal", "quiet_luxury": "minimal", "unisex_minimal": "minimal",
    "athflow": "functional", "outdoor": "functional", "utility": "functional",
    "new_chinese": "cultural", "baroque": "cultural", "y2k": "cultural",
    "elegant": "social", "sweet_cool": "social", "urban_cool_girl": "social",
    "geek_chic": "social", "golfcore": "social", "preppy": "social",
}
FORMALITY_WORD = {"1": "relaxed", "2": "organic", "3": "smart_casual"}


def silhouette(fit_type, slots):
    types = " ".join(s["type"] for s in slots)
    slot_names = [s["slot"] for s in slots]
    if "outer" in slot_names:
        return "layered"
    if "上修身" in fit_type:
        if "下A字" in fit_type:
            return "a_line"
        if "下阔腿" in fit_type or "下宽松" in fit_type:
            return "fitted_top_loose_bottom"
        return "fitted"
    if "上宽松" in fit_type:
        return "relaxed"
    if "上合身" in fit_type:
        return "fitted"
    return "straight"


def material(slots):
    types = " ".join(s["type"] for s in slots)
    if any(w in types for w in ("灯芯绒", "牛仔", "工装")):
        return "textured"
    if any(w in types for w in ("针织", "毛衣", "卫衣", "开衫")):
        return "soft"
    return "soft"


def climate(item):
    types = " ".join(s["type"] for s in item["slots"])
    if any(w in types for w in ("毛衣", "针织", "灯芯绒", "卫衣", "开衫", "外套")):
        return ["cool", "temperate"]
    if any(w in types for w in ("热裤", "短裤", "瑜伽裤", "背心")):
        return ["warm", "temperate"]
    return ["temperate", "cool"]


def to_v2(item):
    p = item["designParams"]
    primary = p["styleId"]
    secondary = [s for s in p.get("mixCompatible", "").split(",") if s]
    for s in [primary] + secondary:
        assert s in FAMILY, f"{item['id']}: 未归一风格 {s}"
    level = int(p["formalityLevel"])
    has_outer = any(s["slot"] == "outer" for s in item["slots"])
    return {
        "id": item["id"],
        "anchorHash": item.get("anchorHash", ""),
        "gender": item["gender"],
        "title": item.get("category", ""),
        "style": {"primary": primary, "secondary": secondary, "styleFamily": FAMILY[primary]},
        "scene": {"primary": "casual_daily", "secondary": [], "formality": level},
        "slots": item["slots"],
        "designParams": {
            "colorStrategy": p.get("colorStrategy", "low_saturation"),
            "materialTendency": material(item["slots"]),
            "silhouette": silhouette(p.get("fitType", ""), item["slots"]),
        },
        "bodyType": item.get("bodyType") or ["通用"],
        "climate": climate(item),
        "tips": item.get("tips", ""),
        "legacy": {
            "scene": item.get("scene", []),
            "formality": FORMALITY_WORD[str(level)],
            "density": "layered" if has_outer else "minimal",
        },
    }


def main():
    new_items = json.load(open(NEW, encoding="utf-8"))
    draft = json.load(open(DRAFT, encoding="utf-8"))
    ids = {e["id"] for e in draft}
    added = [to_v2(i) for i in new_items if i["id"] not in ids]
    draft.extend(added)
    json.dump(draft, open(DRAFT, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print(f"draft: {len(draft)} (added {len(added)})")

    m = json.load(open(MAP, encoding="utf-8"))
    m["scene_style_map"]["casual_daily"]["formality_range"] = [1, 3]
    json.dump(m, open(MAP, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print("map casual_daily -> [1,3]")

    src = open(SCRIPT, encoding="utf-8").read()
    old = '"casual_daily": {"draft": True, "recommended_styles": ["korean_minimal", "japanese_cityboy", "japanese_retro", "japanese_mori", "cleanfit", "unisex_minimal", "vintage", "athflow"],\n                     "formality_range": [1, 4], "gender_all": True},'
    new = old.replace("[1, 4]", "[1, 3]")
    if old in src:
        open(SCRIPT, "w", encoding="utf-8").write(src.replace(old, new))
        print("script range -> [1,3]")
    else:
        print("script range already changed or not found (check manually)")


if __name__ == "__main__":
    main()
