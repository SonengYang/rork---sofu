#!/usr/bin/env python3
"""12-12 追加 3 条复古运动/极简/皮鞋技巧到 App 内置技巧库 style_tips.json。

只追加不改写：原有条目逐字不变；id 已存在就跳过。
文案和生图词保持用户原稿。触发条件按现有引擎改写（引擎只认衣服文本词，条件间是“且”，
单个条件内用“|”表示“或”）：
- 复古运动 -> 运动外套|拉链外套|运动拉链|拉链运动 + 工装裤
  （原文“复古”是风格概念、单件衣服命不中，去掉；“运动拉链外套”“拉链运动外套”
  这两种叫法都覆盖到）；
- 极简 Cityboy -> 长袖|针织衫|修身 + 阔腿裤|工装裤 + 皮带
  （原文把长袖T恤、针织衫、阔腿裤、皮带并列，按文案是上衣二选一，不是两件都要）；
- 皮鞋混搭 -> 休闲裤|阔腿裤|工装裤 + 皮鞋|乐福鞋（原文第二句提到工装裤，一并覆盖）。
数据源：同目录 style_tips_retro_20261212.json。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
TARGET = ROOT / "ios-sofu/Sofu/Resources/style_tips.json"
NEW = pathlib.Path(__file__).with_name("style_tips_retro_20261212.json")


def main() -> None:
    new = json.loads(NEW.read_text(encoding="utf-8"))
    assert len(new) == 3 and len({t["id"] for t in new}) == 3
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
