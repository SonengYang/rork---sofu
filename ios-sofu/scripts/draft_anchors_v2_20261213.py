#!/usr/bin/env python3
"""12-13 锚点 v2 草稿：按用户给的风格库 / 场景正式度 / 新模板，给现有 72 条起草新字段。
只生成草稿和审核表，不改 anchors.json、不改线上表。幂等。
输出：
  anchors_v2_draft_20261213.json      新格式全量锚点（slots、tips、bodyType、id、gender 原样）
  scene_style_map_v2_draft_20261213.json  14 个场景的推荐表（5 个用户原稿 + 9 个草稿）
  anchors_v2_review_20261213.csv      审核对照表
"""
import json, csv, os, collections

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "..", "web-sofu-api", "anchors.json")

STYLE_FAMILIES = {
    "korean": ["korean_minimal", "korean_sporty", "korean_romantic"],
    "japanese": ["japanese_cityboy", "japanese_mori", "japanese_retro"],
    "western": ["french_chic", "american_retro", "british_classic", "street", "vintage"],
    "minimal": ["cleanfit", "quiet_luxury", "unisex_minimal"],
    "functional": ["athflow", "outdoor", "utility"],
    "cultural": ["new_chinese", "baroque", "y2k"],
    "social": ["elegant", "sweet_cool", "urban_cool_girl", "geek_chic", "golfcore", "preppy"],
}
STYLE_ZH = {
    "korean_minimal": "韩系极简", "korean_sporty": "韩系运动", "korean_romantic": "韩系浪漫",
    "japanese_cityboy": "Cityboy", "japanese_mori": "森系", "japanese_retro": "日系复古",
    "french_chic": "法式", "american_retro": "美式复古", "british_classic": "英伦", "street": "街头", "vintage": "复古",
    "cleanfit": "Cleanfit", "quiet_luxury": "静奢", "unisex_minimal": "中性极简",
    "athflow": "运动优雅", "outdoor": "山系/户外", "utility": "工装实用",
    "new_chinese": "新中式", "baroque": "巴洛克", "y2k": "Y2K千禧",
    "elegant": "优雅/名媛", "sweet_cool": "甜酷", "urban_cool_girl": "冷都女", "geek_chic": "Geek Chic",
    "golfcore": "Golfcore", "preppy": "学院风",
}
FAMILY_OF = {s: f for f, ss in STYLE_FAMILIES.items() for s in ss}

SCENE_ZH = {
    "casual_daily": "日常休闲", "weekend_outing": "周末出街",
    "date": "约会", "social_gathering": "社交聚会", "campus": "校园",
    "daily_commute": "日常通勤", "business_casual": "商务休闲", "office_formal": "正式商务",
    "formal_event": "正式活动", "interview": "面试",
    "sports_outdoor": "运动/户外", "travel_vacation": "旅行/度假", "party_night": "派对/夜店",
}

# 推荐表：前 5 个是用户原稿，后 9 个是草稿（draft=True）
SCENE_MAP = {
    "daily_commute": {"recommended_styles": ["cleanfit", "quiet_luxury", "french_chic", "korean_minimal", "elegant", "unisex_minimal"],
                      "formality_range": [5, 7], "gender_all": True},
    "weekend_outing": {"recommended_styles": ["korean_minimal", "japanese_cityboy", "cleanfit", "american_retro", "vintage", "unisex_minimal", "athflow", "french_chic"],
                       "formality_range": [2, 4], "gender_all": True},
    "date": {"recommended_styles": ["french_chic", "elegant", "sweet_cool", "korean_romantic", "vintage"],
             "formality_range": [4, 7],
             "gender_specific": {"female": ["french_chic", "elegant", "sweet_cool", "korean_romantic"],
                                 "male": ["cleanfit", "korean_minimal", "quiet_luxury"],
                                 "unisex": ["cleanfit", "unisex_minimal", "vintage"]}},
    "sports_outdoor": {"recommended_styles": ["athflow", "outdoor", "utility", "korean_sporty"],
                       "formality_range": [1, 3], "gender_all": True},
    "party_night": {"recommended_styles": ["street", "sweet_cool", "urban_cool_girl", "y2k"],
                    "formality_range": [3, 6],
                    "gender_specific": {"female": ["sweet_cool", "urban_cool_girl", "y2k"],
                                        "male": ["street", "american_retro"],
                                        "unisex": ["street", "y2k"]}},
    # ---- 以下 9 个为草稿，待用户审 ----
    "casual_daily": {"draft": True, "recommended_styles": ["korean_minimal", "japanese_cityboy", "japanese_retro", "japanese_mori", "cleanfit", "unisex_minimal", "vintage", "athflow"],
                     "formality_range": [1, 3], "gender_all": True},
    "social_gathering": {"draft": True, "recommended_styles": ["french_chic", "elegant", "korean_romantic", "sweet_cool", "quiet_luxury", "cleanfit", "vintage"],
                         "formality_range": [4, 6],
                         "gender_specific": {"female": ["french_chic", "elegant", "korean_romantic", "sweet_cool"],
                                             "male": ["cleanfit", "quiet_luxury", "vintage"],
                                             "unisex": ["cleanfit", "unisex_minimal"]}},
    "campus": {"draft": True, "recommended_styles": ["preppy", "korean_minimal", "japanese_cityboy", "japanese_retro", "japanese_mori", "geek_chic"],
               "formality_range": [2, 5], "gender_all": True},
    "business_casual": {"draft": True, "recommended_styles": ["quiet_luxury", "cleanfit", "british_classic", "french_chic", "elegant", "korean_minimal"],
                        "formality_range": [5, 8], "gender_all": True},
    "office_formal": {"draft": True, "recommended_styles": ["quiet_luxury", "cleanfit", "british_classic", "elegant"],
                      "formality_range": [7, 9], "gender_all": True},
    "formal_event": {"draft": True, "recommended_styles": ["elegant", "quiet_luxury", "british_classic", "new_chinese", "baroque"],
                     "formality_range": [8, 10], "gender_all": True},
    "interview": {"draft": True, "recommended_styles": ["cleanfit", "quiet_luxury", "korean_minimal", "unisex_minimal", "preppy", "geek_chic"],
                  "formality_range": [6, 9], "gender_all": True},
    "travel_vacation": {"draft": True, "recommended_styles": ["french_chic", "quiet_luxury", "outdoor", "athflow", "korean_minimal", "japanese_cityboy", "american_retro"],
                        "formality_range": [1, 4], "gender_all": True},
}

SILHOUETTE_ZH = {
    "straight": "H型直筒", "fitted": "整体合身", "relaxed": "整体宽松",
    "fitted_top_loose_bottom": "上合身下宽松", "loose_top_fitted_bottom": "上宽松下合身",
    "a_line": "A字/收腰放摆", "layered": "叠穿层次", "long_outer": "长外套竖线",
}
CLIMATES = {"hot", "warm", "temperate", "cool", "cold"}

# id: (主风格, 辅风格[], 主场景, 辅场景[], 正式度, 廓形, 气候[])
D = {
 "anchor_f01": ("cleanfit", ["quiet_luxury"], "daily_commute", ["business_casual"], 6, "straight", ["temperate", "warm"]),
 "anchor_m01": ("cleanfit", ["quiet_luxury"], "daily_commute", ["business_casual", "interview"], 7, "straight", ["temperate", "warm"]),
 "anchor_f02": ("french_chic", ["korean_romantic"], "date", ["weekend_outing", "travel_vacation"], 4, "a_line", ["warm", "temperate"]),
 "anchor_u01": ("unisex_minimal", ["korean_minimal"], "weekend_outing", ["casual_daily"], 2, "relaxed", ["temperate", "cool"]),
 "anchor_20261212_001": ("quiet_luxury", ["cleanfit"], "travel_vacation", ["weekend_outing"], 3, "relaxed", ["hot", "warm"]),
 "anchor_20261212_002": ("quiet_luxury", ["cleanfit"], "business_casual", ["daily_commute"], 6, "straight", ["warm", "hot"]),
 "anchor_20261212_003": ("quiet_luxury", [], "travel_vacation", [], 2, "relaxed", ["hot"]),
 "anchor_20261212_004": ("athflow", [], "sports_outdoor", ["casual_daily"], 2, "relaxed", ["temperate", "warm"]),
 "anchor_20261212_005": ("cleanfit", ["quiet_luxury"], "business_casual", ["weekend_outing"], 5, "straight", ["warm", "hot"]),
 "anchor_20261212_006": ("quiet_luxury", ["preppy"], "business_casual", ["social_gathering"], 7, "layered", ["cool", "temperate"]),
 "anchor_20261212_007": ("outdoor", ["cleanfit"], "sports_outdoor", ["daily_commute"], 3, "layered", ["cool", "cold"]),
 "anchor_20261212_008": ("cleanfit", ["unisex_minimal"], "daily_commute", ["business_casual"], 6, "layered", ["cool", "cold"]),
 "anchor_20261212_009": ("british_classic", ["quiet_luxury"], "business_casual", ["daily_commute", "social_gathering"], 7, "layered", ["cool", "cold"]),
 "anchor_20261212_014": ("vintage", [], "weekend_outing", ["casual_daily"], 2, "fitted_top_loose_bottom", ["cool", "temperate"]),
 "anchor_20261212_015": ("korean_romantic", ["vintage"], "casual_daily", ["date"], 3, "fitted_top_loose_bottom", ["temperate"]),
 "anchor_20261212_016": ("japanese_retro", ["vintage"], "casual_daily", ["travel_vacation"], 3, "layered", ["cool", "temperate"]),
 "anchor_20261212_017": ("korean_minimal", ["vintage"], "casual_daily", ["weekend_outing"], 2, "relaxed", ["cool"]),
 "anchor_20261212_018": ("vintage", ["sweet_cool", "street"], "weekend_outing", ["date", "party_night"], 3, "loose_top_fitted_bottom", ["cool", "temperate"]),
 "anchor_20261212_019": ("japanese_retro", ["vintage", "preppy"], "casual_daily", ["campus", "daily_commute"], 3, "layered", ["cool"]),
 "anchor_20261212_020": ("japanese_retro", ["vintage"], "casual_daily", ["travel_vacation"], 2, "relaxed", ["cool", "cold"]),
 "anchor_20261212_021": ("japanese_mori", ["japanese_retro"], "casual_daily", ["campus"], 3, "relaxed", ["cool"]),
 "anchor_20261212_022": ("japanese_cityboy", ["utility"], "weekend_outing", ["casual_daily"], 2, "layered", ["cool"]),
 "anchor_20261212_023": ("japanese_cityboy", ["athflow"], "casual_daily", ["weekend_outing"], 2, "relaxed", ["cool"]),
 "anchor_20261212_024": ("japanese_cityboy", ["utility"], "casual_daily", ["daily_commute"], 3, "layered", ["cool"]),
 "anchor_20261212_025": ("japanese_retro", ["utility", "outdoor"], "weekend_outing", ["casual_daily", "sports_outdoor"], 2, "layered", ["cool", "cold"]),
 "anchor_20261212_026": ("utility", ["japanese_cityboy"], "weekend_outing", ["casual_daily"], 2, "layered", ["cool"]),
 "anchor_20261212_027": ("japanese_cityboy", [], "casual_daily", ["daily_commute"], 3, "layered", ["cool"]),
 "anchor_20261212_028": ("japanese_retro", ["street"], "weekend_outing", ["casual_daily"], 2, "layered", ["cool"]),
 "anchor_20261212_029": ("street", ["japanese_cityboy"], "casual_daily", ["daily_commute"], 3, "straight", ["cool"]),
 "anchor_20261212_030": ("street", ["japanese_cityboy"], "weekend_outing", ["casual_daily"], 2, "relaxed", ["cold"]),
 "anchor_20261212_031": ("japanese_cityboy", [], "casual_daily", ["weekend_outing"], 2, "relaxed", ["temperate", "warm"]),
 "anchor_20261212_032": ("preppy", ["vintage"], "date", ["daily_commute", "campus"], 5, "layered", ["cool"]),
 "anchor_20261212_033": ("street", ["utility"], "party_night", ["weekend_outing"], 3, "relaxed", ["cool"]),
 "anchor_20261212_034": ("quiet_luxury", ["cleanfit"], "date", ["social_gathering", "weekend_outing"], 5, "straight", ["temperate", "cool"]),
 "anchor_20261212_035": ("vintage", ["quiet_luxury"], "date", ["daily_commute"], 6, "fitted", ["cool", "temperate"]),
 "anchor_20261212_036": ("vintage", [], "weekend_outing", ["casual_daily"], 2, "relaxed", ["warm", "temperate"]),
 "anchor_20261212_037": ("preppy", ["vintage"], "campus", ["casual_daily"], 4, "relaxed", ["cool"]),
 "anchor_20261212_038": ("quiet_luxury", ["unisex_minimal"], "formal_event", ["office_formal", "party_night"], 8, "straight", ["cool", "temperate"]),
 "anchor_20261212_039": ("cleanfit", ["vintage"], "weekend_outing", ["date"], 3, "fitted", ["cool", "temperate"]),
 "anchor_f_office_01": ("cleanfit", ["elegant"], "daily_commute", ["business_casual"], 6, "layered", ["temperate", "cool"]),
 "anchor_f_interview_01": ("cleanfit", ["unisex_minimal"], "interview", ["daily_commute"], 7, "straight", ["temperate", "warm"]),
 "anchor_f_creative_01": ("cleanfit", ["french_chic"], "daily_commute", ["casual_daily"], 5, "relaxed", ["warm", "temperate"]),
 "anchor_f_general_01": ("korean_minimal", ["elegant"], "daily_commute", ["casual_daily"], 5, "a_line", ["cool", "temperate"]),
 "anchor_f_daily_01": ("unisex_minimal", ["cleanfit"], "daily_commute", ["casual_daily"], 5, "straight", ["temperate", "warm"]),
 "anchor_m_interview_04": ("cleanfit", ["quiet_luxury"], "interview", ["office_formal"], 9, "straight", ["temperate", "warm", "cool"]),
 "anchor_m_interview_05": ("cleanfit", [], "interview", ["business_casual", "daily_commute"], 8, "straight", ["temperate", "warm", "cool"]),
 "anchor_m_interview_06": ("cleanfit", ["preppy"], "interview", ["daily_commute"], 7, "straight", ["temperate", "warm", "cool"]),
 "anchor_m_casual_01": ("korean_minimal", ["athflow"], "casual_daily", ["campus", "weekend_outing"], 2, "relaxed", ["cool"]),
 "anchor_m_casual_02": ("vintage", ["cleanfit"], "casual_daily", ["weekend_outing"], 2, "relaxed", ["cool"]),
 "anchor_m_casual_03": ("korean_minimal", ["cleanfit"], "casual_daily", ["campus"], 2, "layered", ["cool", "cold"]),
 "anchor_m_casual_04": ("geek_chic", ["preppy"], "daily_commute", ["date", "campus"], 5, "layered", ["cool"]),
 "anchor_m_casual_05": ("cleanfit", [], "weekend_outing", ["casual_daily"], 2, "straight", ["warm", "temperate"]),
 "anchor_f_autumn_01": ("british_classic", ["vintage"], "daily_commute", ["weekend_outing"], 6, "long_outer", ["cool"]),
 "anchor_f_autumn_02": ("vintage", [], "weekend_outing", ["casual_daily"], 3, "fitted_top_loose_bottom", ["temperate", "cool"]),
 "anchor_f_autumn_03": ("vintage", ["elegant"], "daily_commute", ["business_casual"], 6, "layered", ["cool"]),
 "anchor_f_autumn_04": ("korean_minimal", ["vintage"], "casual_daily", ["daily_commute"], 3, "layered", ["cold"]),
 "anchor_f_autumn_05": ("quiet_luxury", ["cleanfit"], "daily_commute", ["business_casual", "weekend_outing"], 7, "long_outer", ["cold", "cool"]),
 "anchor_f_autumn_06": ("korean_minimal", ["vintage"], "weekend_outing", ["travel_vacation"], 2, "layered", ["cool", "cold"]),
 "anchor_m_autumn_01": ("korean_minimal", ["cleanfit"], "daily_commute", ["weekend_outing", "date"], 5, "layered", ["cool"]),
 "anchor_m_autumn_02": ("preppy", ["british_classic"], "daily_commute", ["campus", "social_gathering"], 6, "layered", ["cool"]),
 "anchor_m_autumn_03": ("american_retro", ["utility"], "weekend_outing", ["casual_daily"], 3, "layered", ["cool"]),
 "anchor_m_autumn_04": ("cleanfit", ["quiet_luxury"], "daily_commute", ["casual_daily"], 5, "straight", ["cool"]),
 "anchor_m_autumn_05": ("vintage", ["american_retro"], "weekend_outing", ["date"], 3, "straight", ["cool"]),
 "anchor_m_autumn_06": ("vintage", ["american_retro"], "date", ["weekend_outing"], 4, "layered", ["cool", "cold"]),
 "anchor_f_daily_01_new": ("cleanfit", ["french_chic"], "daily_commute", ["business_casual"], 6, "straight", ["temperate", "warm"]),
 "anchor_f_daily_02": ("korean_minimal", ["cleanfit"], "weekend_outing", ["casual_daily"], 3, "fitted_top_loose_bottom", ["warm", "temperate"]),
 "anchor_f_daily_03": ("cleanfit", ["french_chic"], "daily_commute", ["weekend_outing", "travel_vacation"], 5, "fitted", ["hot", "warm"]),
 "anchor_f_daily_04": ("american_retro", ["vintage"], "weekend_outing", ["travel_vacation"], 3, "fitted_top_loose_bottom", ["temperate"]),
 "anchor_f_daily_05": ("french_chic", [], "weekend_outing", ["date"], 4, "straight", ["warm"]),
 "anchor_f_daily_06": ("vintage", ["american_retro"], "weekend_outing", ["date"], 3, "fitted_top_loose_bottom", ["cool", "temperate"]),
 "anchor_f_daily_07": ("elegant", ["korean_minimal"], "casual_daily", ["daily_commute", "campus"], 4, "straight", ["temperate", "cool"]),
 "anchor_f_daily_08": ("athflow", [], "weekend_outing", ["sports_outdoor", "travel_vacation"], 2, "fitted_top_loose_bottom", ["temperate", "cool"]),
}


# ---- 互搭表（用户 12-13 原稿，归一后存 style_mix_20261213.json）----
MIX = json.load(open(os.path.join(HERE, "style_mix_20261213.json"), encoding="utf-8"))["bands"]
MIX_SETS = {b: {k: {frozenset(p) for p in v[k]} for k in v} for b, v in MIX.items()}


def mix_bands(f):
    out = []
    if 1 <= f <= 4: out.append("formality_1_4")
    if 4 <= f <= 7: out.append("formality_4_7")
    if 7 <= f <= 10: out.append("formality_7_10")
    return out


def mix_grade(a, b, f):
    """两风格在正式度 f 下的互搭等级：avoid 任一段命中即过滤；否则跨段取最好。
    返回 (等级名, 分数)：pure100 / safe90 / mixed80（含表外组合）/ avoid0。"""
    if a == b:
        return ("pure", 100)
    key = frozenset((a, b))
    grades = []
    for band in mix_bands(f):
        s = MIX_SETS[band]
        if key in s["avoid_pairs"]:
            return ("avoid", 0)
        grades.append("safe" if key in s["safe_pairs"] else "mixed")
    return ("safe", 90) if "safe" in grades else ("mixed", 80)


def styles_for(scene, gender):
    m = SCENE_MAP[scene]
    out = list(m["recommended_styles"])
    gs = m.get("gender_specific")
    if gs:  # 用户选：性别列表 + 总列表合并
        for s in gs.get(gender, []):
            if s not in out:
                out.append(s)
    return out


def main():
    src = json.load(open(SRC, encoding="utf-8"))
    assert len(src) == 72, len(src)
    assert set(D) == {a["id"] for a in src}, set(D) ^ {a["id"] for a in src}
    out, problems = [], []
    for a in src:
        sp, ss, cp, cs, f, sil, cl = D[a["id"]]
        for s in [sp] + ss:
            assert s in FAMILY_OF, (a["id"], s)
        for c in [cp] + cs:
            assert c in SCENE_MAP, (a["id"], c)
        assert sil in SILHOUETTE_ZH and set(cl) <= CLIMATES and 1 <= f <= 10
        lo, hi = SCENE_MAP[cp]["formality_range"]
        if not lo <= f <= hi:
            problems.append(f"{a['id']} 正式度 {f} 不在主场景 {cp} 区间 {lo}-{hi}")
        dp = a["designParams"]
        out.append({
            "id": a["id"],
            "anchorHash": a.get("anchorHash"),
            "gender": a.get("gender"),
            "title": a["category"],  # 原分类名只留作卡片显示名，不参与筛选
            "style": {"primary": sp, "secondary": ss, "styleFamily": FAMILY_OF[sp]},
            "scene": {"primary": cp, "secondary": cs, "formality": f},
            "slots": a["slots"],
            "designParams": {"colorStrategy": dp.get("colorStrategy"),
                             "materialTendency": dp.get("materialTendency"),
                             "silhouette": sil},
            "bodyType": a.get("bodyType") or ["通用"],
            "climate": cl,
            "tips": a["tips"],
            "legacy": {"scene": a["scene"], "formality": dp.get("formality"), "density": dp.get("density")},
        })

    json.dump(out, open(os.path.join(HERE, "anchors_v2_draft_20261213.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    json.dump({"style_zh": STYLE_ZH, "style_families": STYLE_FAMILIES, "scene_zh": SCENE_ZH,
               "silhouette_zh": SILHOUETTE_ZH, "scene_style_map": SCENE_MAP},
              open(os.path.join(HERE, "scene_style_map_v2_draft_20261213.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    with open(os.path.join(HERE, "anchors_v2_review_20261213.csv"), "w", encoding="utf-8-sig", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["序号", "id", "性别", "原分类名", "原场景", "主风格", "辅风格", "主场景", "辅场景", "正式度", "廓形", "气候", "单品"])
        for i, x in enumerate(out, 1):
            w.writerow([i, x["id"], x["gender"], x["title"], "/".join(x["legacy"]["scene"]),
                        STYLE_ZH[x["style"]["primary"]], "、".join(STYLE_ZH[s] for s in x["style"]["secondary"]),
                        SCENE_ZH[x["scene"]["primary"]], "、".join(SCENE_ZH[s] for s in x["scene"]["secondary"]),
                        x["scene"]["formality"], SILHOUETTE_ZH[x["designParams"]["silhouette"]], "/".join(x["climate"]),
                        " + ".join(s["type"] for s in x["slots"])])

    # 覆盖统计：场景（主或辅）+ 正式度在推荐区间 + 主风格在推荐风格（性别合并）
    print("问题：", problems or "无")
    print("主风格分布：", collections.Counter(STYLE_ZH[x["style"]["primary"]] for x in out).most_common())
    unused = [STYLE_ZH[s] for s in STYLE_ZH if not any(s == x["style"]["primary"] for x in out)]
    print("没有锚点做主风格：", unused)
    for g in ["female", "male"]:
        print(f"--- {g} ---")
        for c in SCENE_MAP:
            lo, hi = SCENE_MAP[c]["formality_range"]
            rec = styles_for(c, g)
            pool = [x for x in out if x["gender"] in (g, "unisex")
                    and (x["scene"]["primary"] == c or c in x["scene"]["secondary"])
                    and lo <= x["scene"]["formality"] <= hi]
            hit = [x for x in pool if x["style"]["primary"] in rec]
            per = collections.Counter(STYLE_ZH[x["style"]["primary"]] for x in hit)
            empty = [STYLE_ZH[s] for s in rec if s not in {x["style"]["primary"] for x in hit}]
            print(f"{SCENE_ZH[c]}：场景池 {len(pool)}，风格对上 {len(hit)} {dict(per)}；下拉里 0 条的风格：{empty}")

    # 12-13 用户定：正式度在同一区间的锚点可以互相参考（不看场景标签），本场景的锚点排前面。
    print("\n=== 按正式度互相参考后 ===")
    for g in ["female", "male"]:
        print(f"--- {g} ---")
        for c in SCENE_MAP:
            lo, hi = SCENE_MAP[c]["formality_range"]
            rec = styles_for(c, g)
            pool = [x for x in out if x["gender"] in (g, "unisex") and lo <= x["scene"]["formality"] <= hi]
            own = [x for x in pool if x["scene"]["primary"] == c or c in x["scene"]["secondary"]]
            hit = [x for x in pool if x["style"]["primary"] in rec or set(x["style"]["secondary"]) & set(rec)]
            per = collections.Counter(STYLE_ZH[x["style"]["primary"]] for x in hit)
            empty = [STYLE_ZH[s] for s in rec
                     if not any(s == x["style"]["primary"] or s in x["style"]["secondary"] for x in pool)]
            print(f"{SCENE_ZH[c]} {lo}-{hi}：正式度池 {len(pool)}（本场景 {len(own)}），风格对上 {len(hit)}；下拉里 0 条的风格：{empty}")

    # 互搭审计：锚点内部任意两风格（主+辅、辅+辅）命中 avoid 的组合。
    print("\n=== 互搭审计（锚点内部组合）===")
    bad = []
    for x in out:
        styles = [x["style"]["primary"]] + x["style"]["secondary"]
        for i in range(len(styles)):
            for j in range(i + 1, len(styles)):
                g, _ = mix_grade(styles[i], styles[j], x["scene"]["formality"])
                if g == "avoid":
                    bad.append(f"{x['id']} {styles[i]}+{styles[j]} f={x['scene']['formality']}")
    print("命中不建议：", bad or "无")

    # 完整模拟：性别 → 场景正式度区间 → 选定风格（下拉=推荐表）→ 与锚点主风格互搭打分，avoid 过滤 → 数候选。
    # 锚点主风格不在推荐表里也能进候选（只看互搭表）；辅风格命中选定风格时按其等级算，多个取最好。
    print("\n=== 完整模拟（每场景×性别×下拉风格的候选锚点数，<2 的列出）===")
    for g in ["female", "male"]:
        for c in SCENE_MAP:
            lo, hi = SCENE_MAP[c]["formality_range"]
            pool = [x for x in out if x["gender"] in (g, "unisex") and lo <= x["scene"]["formality"] <= hi]
            own_ids = {x["id"] for x in pool if x["scene"]["primary"] == c or c in x["scene"]["secondary"]}
            pool.sort(key=lambda x: x["id"] not in own_ids)  # 本场景锚点优先，只影响排序不影响计数
            lows = []
            for sel in styles_for(c, g):
                cand = []
                for x in pool:
                    grades = [mix_grade(sel, x["style"]["primary"], x["scene"]["formality"])]
                    grades += [mix_grade(sel, s, x["scene"]["formality"]) for s in x["style"]["secondary"]]
                    best = max(grades, key=lambda t: t[1])
                    if best[0] != "avoid":
                        cand.append((x["id"], best))
                if len(cand) < 2:
                    lows.append(f"{STYLE_ZH[sel]}:{len(cand)}条")
            print(f"{g} {SCENE_ZH[c]}：池 {len(pool)}；不足2条的下拉风格：{lows or '无'}")


if __name__ == "__main__":
    main()
