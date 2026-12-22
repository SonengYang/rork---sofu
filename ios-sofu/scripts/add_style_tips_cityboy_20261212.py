#!/usr/bin/env python3
"""12-12 追加 2 条 Cityboy 技巧到 App 内置技巧库 style_tips.json（62 -> 64）。

只追加不改写：原有条目逐字不变；id 已存在就跳过。
文案和生图词保持用户原稿。触发条件按现有引擎改写（引擎只认衣服文本词，条件间是“且”，
单个条件内用“|”表示“或”）：
- 亮色点睛 -> 工装 + 黑|灰|卡其|棕|军绿|橄榄绿
  （原文“日系”“叠穿”“深色系”是风格概念、单件衣服命不中：去掉前两个，
  “深色系”改成深色和大地色的具体颜色词）；
- Cityboy 叠穿 -> 夹克|马甲 + 衬衫
  （原文四个词全要等于夹克、衬衫、马甲三件都在一身里，锚点里没有任何一套三件齐全；
  按文案是“夹克或马甲”套在衬衫外面，去掉命不中的“叠穿”）。
数据源：同目录 style_tips_cityboy_20261212.json。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
TARGET = ROOT / "ios-sofu/Sofu/Resources/style_tips.json"
NEW = pathlib.Path(__file__).with_name("style_tips_cityboy_20261212.json")


def main() -> None:
    new = json.loads(NEW.read_text(encoding="utf-8"))
    assert len(new) == 2 and len({t["id"] for t in new}) == 2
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
