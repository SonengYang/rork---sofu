#!/usr/bin/env python3
"""12-12 追加 4 条色彩心理技巧到 App 内置技巧库 style_tips.json。

只追加不改写：原有条目逐字不变；id 已存在就跳过。
文案和生图词保持用户原稿。触发条件按现有引擎改写：
- 颜色词改成衣服文本能命中的写法（黑、橄榄绿|绿色|军绿、炭灰|深灰|灰色、酒红|红色）；
- 场景词改成新的 occasions 字段（App 的场合名）：高端社交/晚宴→商务正装|聚会|婚礼，
  放松/休闲→休闲|约会，职场/通勤/商务→通勤|见客户|商务正装|面试；
- “转运”没有对应场合，酒红那条不设 occasions，只靠颜色命中。
数据源：同目录 style_tips_color_20261212.json。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
TARGET = ROOT / "ios-sofu/Sofu/Resources/style_tips.json"
NEW = pathlib.Path(__file__).with_name("style_tips_color_20261212.json")


def main() -> None:
    new = json.loads(NEW.read_text(encoding="utf-8"))
    assert len(new) == 4 and len({t["id"] for t in new}) == 4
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
    # 文本拼接：原条目逐字不动，新条目沿用数据文件里的原样排版。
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
