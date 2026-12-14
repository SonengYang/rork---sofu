#!/usr/bin/env python3
"""把 social_gathering 第四轮 4 条并进 v2 草稿。区间已在草稿里是 [4,6]，不动。幂等。"""
import json, os
HERE = os.path.dirname(os.path.abspath(__file__))
NEW = os.path.join(HERE, "anchors_social_gathering_round4_20261213.json")
DRAFT = os.path.join(HERE, "anchors_v2_draft_20261213.json")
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
FORMALITY_WORD = {"2": "organic", "3": "smart_casual", "4": "formal", "5": "formal", "6": "formal"}
def silhouette(fit_type, slots):
    if any(s["slot"] == "outer" for s in slots): return "layered"
    if "上修身" in fit_type:
        if "下A字" in fit_type: return "a_line"
        if "下阔腿" in fit_type or "下宽松" in fit_type: return "fitted_top_loose_bottom"
        return "fitted"
    if "上宽松" in fit_type: return "relaxed"
    if "上合身" in fit_type: return "fitted"
    return "straight"
def material(slots):
    types = " ".join(s["type"] for s in slots)
    if any(w in types for w in ("灯芯绒", "牛仔", "工装")): return "textured"
    return "soft"
def climate(item):
    types = " ".join(s["type"] for s in item["slots"])
    if any(w in types for w in ("毛衣", "针织", "灯芯绒", "卫衣", "开衫", "外套")): return ["cool", "temperate"]
    if any(w in types for w in ("热裤", "短裤", "瑜伽裤", "背心")): return ["warm", "temperate"]
    return ["temperate", "cool"]
def to_v2(item):
    p = item["designParams"]; primary = p["styleId"]
    secondary = [s for s in p.get("mixCompatible", "").split(",") if s]
    for s in [primary] + secondary: assert s in FAMILY, f"{item['id']}: {s}"
    level = int(p["formalityLevel"])
    return {
        "id": item["id"], "anchorHash": item.get("anchorHash", ""), "gender": item["gender"],
        "title": item.get("category", ""),
        "style": {"primary": primary, "secondary": secondary, "styleFamily": FAMILY[primary]},
        "scene": {"primary": "social_gathering", "secondary": [], "formality": level},
        "slots": item["slots"],
        "designParams": {"colorStrategy": p.get("colorStrategy", "low_saturation"), "materialTendency": material(item["slots"]), "silhouette": silhouette(p.get("fitType", ""), item["slots"])},
        "bodyType": item.get("bodyType") or ["通用"], "climate": climate(item), "tips": item.get("tips", ""),
        "legacy": {"scene": item.get("scene", []), "formality": FORMALITY_WORD[str(level)], "density": "layered" if any(s["slot"]=="outer" for s in item["slots"]) else "minimal"},
    }
def main():
    new_items = json.load(open(NEW, encoding="utf-8"))
    draft = json.load(open(DRAFT, encoding="utf-8"))
    ids = {e["id"] for e in draft}
    added = [to_v2(i) for i in new_items if i["id"] not in ids]
    draft.extend(added)
    assert len(draft) == 180, len(draft)
    json.dump(draft, open(DRAFT, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print(f"draft: {len(draft)} (added {len(added)})")
if __name__ == "__main__": main()
