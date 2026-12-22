#!/usr/bin/env python3
"""12-12 追加 6 条马甲技巧到 App 内置技巧库 style_tips.json。

只追加不改写：原有条目逐字不变；id 已存在就跳过。
文案和生图词保持用户原稿。触发条件按现有引擎改写（引擎只认衣服文本词）：
- 显瘦 -> 马甲 + 高腰|直筒；大衣叠穿 -> 马甲 + 大衣；
- 西装 -> 马甲 + 西装，occasions 通勤|见客户|商务正装|面试；
- 复古巴恩风 -> 马甲 + 牛仔|工装|格纹；
- 日系松弛 -> 马甲 + 宽松|衬衫|卫衣|灯芯绒，occasions 休闲；
- 学院风 -> 马甲 + 半身裙|百褶|短裙，文案含“少女感”，gender=female。
数据源：同目录 style_tips_vest_20261212.json。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
TARGET = ROOT / "ios-sofu/Sofu/Resources/style_tips.json"
NEW = pathlib.Path(__file__).with_name("style_tips_vest_20261212.json")


def main() -> None:
    new = json.loads(NEW.read_text(encoding="utf-8"))
    assert len(new) == 6 and len({t["id"] for t in new}) == 6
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
