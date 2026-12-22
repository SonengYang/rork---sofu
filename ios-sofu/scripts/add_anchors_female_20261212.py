#!/usr/bin/env python3
"""12-12 追加 8 条女士锚点（anchor_20261212_014–021）。

编号从 014 开始是用户原稿如此（010–013 未提供），照原样保留。

只追加不改写：原有条目逐字不变；id 已存在就跳过。
同时写 App 内置文件和后台内置文件（两份必须一致）。
线上表另由 POST /v1/anchors 按 id 追加（见同目录说明）。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
FILES = [ROOT / "ios-sofu/Sofu/Resources/anchors.json", ROOT / "web-sofu-api/anchors.json"]
NEW = pathlib.Path(__file__).with_name("anchors_female_20261212.json")


def main() -> None:
    new = json.loads(NEW.read_text(encoding="utf-8"))
    assert len(new) == 8 and len({a["id"] for a in new}) == 8
    for a in new:
        assert a["gender"] == "female" and a["slots"] and a["tips"]
    texts = [f.read_text(encoding="utf-8") for f in FILES]
    assert texts[0] == texts[1], "两份内置锚点文件不一致"
    old = json.loads(texts[0])
    ids = {a["id"] for a in old}
    if all(a["id"] in ids for a in new):
        print("already added:", len(old))
        return
    assert not any(a["id"] in ids for a in new), "部分已存在，需手动核对"
    # 文本拼接：原条目逐字不动，新条目沿用数据文件里的原样排版。
    body = NEW.read_text(encoding="utf-8").strip()
    assert body.startswith("[") and body.endswith("]")
    head = texts[0].rstrip()
    assert head.endswith("]")
    out = head[:-1].rstrip() + ",\n" + body[1:-1].strip("\n") + "\n]\n"
    merged = json.loads(out)
    assert merged[: len(old)] == old and merged[len(old):] == new
    for f in FILES:
        f.write_text(out, encoding="utf-8")
    print(len(old), "->", len(merged))


if __name__ == "__main__":
    main()
