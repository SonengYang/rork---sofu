#!/usr/bin/env python3
"""12-12 追加 8 条卫衣技巧到 App 内置技巧库 style_tips.json。

只追加不改写：原有条目逐字不变；id 已存在就跳过。
文案和生图词保持用户原稿。触发条件按现有引擎改写（引擎只认衣服文本词）：
- 配西装裤 -> 卫衣 + 西装裤|西裤；
- 配牛仔裤 -> 卫衣 + 牛仔裤 + 直筒（原文“直筒裤”命不中“直筒牛仔裤”这个写法）；
- 配半身裙 -> 卫衣 + 半身裙|长裙|百褶裙|直筒裙，文案含“女人味”，gender=female；
- 配长大衣 -> 卫衣 + 大衣（“秋冬”不是衣服文本，去掉）；
- 配皮夹克 -> 卫衣 + 皮夹克|皮衣（原文第三个条件“外套”皮夹克命不中，去掉）；
- 叠穿衬衫 -> 卫衣 + 衬衫（“叠穿”单件命不中，去掉）；
- 高级感秘诀 -> 只看卫衣（“高级感”“配色”命不中任何衣服）；
- 鞋子风格 -> 卫衣 + 运动鞋|短靴|乐福鞋|皮鞋（“鞋子”“风格”命不中）。
数据源：同目录 style_tips_sweatshirt_20261212.json。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
TARGET = ROOT / "ios-sofu/Sofu/Resources/style_tips.json"
NEW = pathlib.Path(__file__).with_name("style_tips_sweatshirt_20261212.json")


def main() -> None:
    new = json.loads(NEW.read_text(encoding="utf-8"))
    assert len(new) == 8 and len({t["id"] for t in new}) == 8
    for t in new:
        assert len(t["tipTexts"]) == 3 and t["imagePromptModifier"] and t["avoidPrompt"]
        assert "必须" not in "".join(t["tipTexts"])
    text = TARGET.read_text(encoding="utf-8")
    old = json.loads(text)
    ids = {t["id"] for t in old}
    if all(t["id"] in ids for t in new):
        print("already added:", len(old))
        return
    assert not any(t["id"] in ids for t in new), "部分已存在，需手动核对"
    body = NEW.read_text(encoding="utf-8").strip()
    assert body.startswith("[") and body.endswith("]")
    head = text.rstrip()
    assert head.endswith("]")
    out = head[:-1].rstrip() + ",\n" + body[1:-1].strip("\n") + "\n]\n"
    merged = json.loads(out)
    assert merged[: len(old)] == old and merged[len(old):] == new
    TARGET.write_text(out, encoding="utf-8")
    print(len(old), "->", len(merged))


if __name__ == "__main__":
    main()
