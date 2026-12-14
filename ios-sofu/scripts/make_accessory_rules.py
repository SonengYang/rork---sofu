# 生成 Sofu/Resources/accessory_rules.json（任务六：配饰规则库；任务九：文案数组 + 生图字段）。
# triggerCondition 的键：neckline 领口 / scene 场合 / fabric 面料 / pattern 图案 / skin 肤色 / gender 性别 / style 风格。
# 值里用 | 表示“或”；规则的所有键都要成立。priorityLevel 越大越优先。
# absenceTips 是衣橱里没有这类配饰时的提示（多种说法），按“无则不显”只进缺件池/每周卡，不上每日卡片，也不写“必须”。
# imagePromptModifier：英文生图词，只在衣橱里真有、并且已配上这件配饰时才拼进试穿提示词。
import json, pathlib
WORK = "通勤|面试|见客户|商务正装"
PARTY = "约会|聚会|婚礼"
R = [
 ("print_ring", {"pattern":"印花"}, "素圈戒指", 100,
  ["上衣已经很热闹，最多一枚素圈戒指就够了。",
   "花色上衣不用再加首饰，一枚素圈戒指刚好。",
   "上身够抢眼时做减法，手上一枚素戒就很好。"],
  "a single plain band ring, minimal jewelry"),
 ("work_v_fine", {"neckline":"V领|方领|U领","scene":WORK}, "细链项链", 90,
  ["领口留白多，一条极简细链就能让通勤装更精致。",
   "通勤的V领、方领配一条细链，低调又有质感。",
   "开阔的领口加一根细细的链子，职场里刚刚好。"],
  "delicate fine chain necklace at the open neckline"),
 ("work_watch_m", {"scene":WORK,"gender":"男"}, "钢带手表", 85,
  ["一块简洁的钢带手表，是通勤装最低调的质感细节。",
   "钢带手表露出袖口一点，是职场里最稳的配件。",
   "通勤日的手腕上有块简洁的表，整体更利落。"],
  "minimalist steel bracelet watch on the wrist"),
 ("work_stud_f", {"scene":WORK,"gender":"女"}, "珍珠耳钉", 80,
  ["一对小珍珠耳钉，存在感低又提气色。",
   "小巧的珍珠耳钉，适合每天上班戴。",
   "耳垂上一点珍珠光，通勤装就多了精致感。"],
  "small pearl stud earrings"),
 ("party_v_pendant", {"neckline":"V领|方领|U领","scene":PARTY}, "长吊坠项链", 85,
  ["V领配一条长吊坠，领口刚好被填满，比例更顺。",
   "约会的V领装，一条长吊坠就是现成的焦点。",
   "领口开阔时，一条落在领口里的吊坠最出彩。"],
  "long pendant necklace falling into the neckline"),
 ("party_ear_f", {"scene":PARTY,"gender":"女"}, "长线条耳饰", 75,
  ["特别的日子，一对长耳饰会成为整套的高光。",
   "约会和聚会，让一对垂坠耳饰随动作轻轻晃。",
   "长线条耳饰能拉长脸型，也让整套更有记忆点。"],
  "statement drop earrings, clearly visible"),
 ("party_pendant_m", {"scene":PARTY,"gender":"男"}, "小吊坠项链", 70,
  ["一条小吊坠项链，让约会装多一点设计感。",
   "领口里露一点小吊坠，男生的约会装也能有细节。",
   "简单的小吊坠，让整套不那么像上班穿的。"],
  "small pendant necklace on a thin chain"),
 ("turtle_pendant", {"neckline":"高领","pattern":"纯色"}, "长吊坠项链", 65,
  ["纯色高领加一条长吊坠，脖子和上身都被拉长。",
   "高领外面挂一条长链子，竖线让人更显高。",
   "素色高领最适合叠一条长吊坠当点睛。"],
  "long pendant necklace layered over a solid turtleneck"),
 ("rough_pearl", {"fabric":"粗犷"}, "珍珠项链", 60,
  ["牛仔、粗针织这类硬朗面料，配一点珍珠的柔光会很好看。",
   "硬朗的面料配一串珍珠，刚柔对比很有味道。",
   "粗针织和牛仔加点珍珠，整套就柔和下来了。"],
  "pearl necklace softening the rugged fabric"),
 ("silk_silver", {"fabric":"丝缎"}, "细银链", 60,
  ["丝缎本身有光泽，配一条细银链更清爽。",
   "缎面已经够亮，细细的银链刚好不抢戏。",
   "丝质上衣搭一根银链，光泽感更统一。"],
  "fine silver chain necklace"),
 ("sharp_geo", {"style":"干练"}, "几何金属饰品", 50,
  ["线条硬朗的几何金属款，和干练的感觉最搭。",
   "方形、线条感的金属饰品，会让干练更明确。",
   "干练风配几何金属，利落感从细节里出来。"],
  "geometric metal jewelry with clean sharp lines"),
 ("soft_pearl", {"style":"温柔"}, "珍珠饰品", 50,
  ["圆润的珍珠和温柔的风格最合拍。",
   "温柔风加一点珍珠，整个人更柔和。",
   "珍珠的柔光最能衬出温柔的感觉。"],
  "soft lustrous pearl jewelry"),
 ("warm_gold", {"skin":"暖皮"}, "金色饰品", 40,
  ["暖肤色戴金色饰品更提亮。",
   "金色和暖肤色最合拍，气色会更好。",
   "暖调皮肤配金饰，脸周围会亮起来。"],
  "warm gold-toned jewelry"),
 ("cool_silver", {"skin":"冷皮"}, "银色饰品", 40,
  ["冷肤色戴银色或铂金饰品更清透。",
   "银色饰品和冷肤色放在一起特别干净。",
   "冷调皮肤配银饰，整个人更清爽通透。"],
  "cool silver-toned jewelry"),
 ("casual_cap", {"scene":"休闲"}, "棒球帽", 30,
  ["周末一顶棒球帽，松弛又不费力。",
   "休闲日戴顶棒球帽，随性感一下就有了。",
   "一顶棒球帽，是周末最省事的造型配件。"],
  "casual baseball cap"),
]
out = []
for i,c,t,p,tips,mod in R:
    assert len(tips) >= 2, i
    for x in tips:
        assert "必须" not in x, i
    out.append(dict(id=i, triggerCondition=c, suggestedType=t, priorityLevel=p,
                    absenceTips=tips, imagePromptModifier=mod))
assert len({o["id"] for o in out}) == len(out)
p = pathlib.Path(__file__).resolve().parents[1] / "Sofu/Resources/accessory_rules.json"
p.write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
print(len(out), p)
