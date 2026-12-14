#!/usr/bin/env python3
"""12-13 追加 5 条锚点（anchor_f_office_01 / f_interview_01 / f_creative_01 / f_general_01 / f_daily_01）。

格式与现有库完全一致（InspirationAnchor：id/anchorHash/gender/category/scene/bodyType/designParams/slots/tips），
原样追加：39 条旧锚点逐字不变；id 已存在就跳过。
同时写 App 内置文件和后台内置文件（两份必须一致）。
线上表另由 post_anchors_office_20261213.py 按 POST /v1/anchors 追加并核对。
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
FILES = [ROOT / "ios-sofu/Sofu/Resources/anchors.json", ROOT / "web-sofu-api/anchors.json"]
NEW = pathlib.Path(__file__).with_name("anchors_office_20261213.json")


def main() -> None:
    new = json.loads(NEW.read_text(encoding="utf-8"))
    assert len(new) == 5 and len({a["id"] for a in new}) == 5
    for a in new:
        assert a["slots"] and a["tips"] and a["category"]
    texts = [f.read_text(encoding="utf-8") for f in FILES]
    assert texts[0] == texts[1], "两份内置锚点文件不一致"
    old = json.loads(texts[0])
    ids = {a["id"] for a in old}
    if all(a["id"] in ids for a in new):
        print("already added:", len(old))
        return
    assert not any(a["id"] in ids for a in new), "部分已存在，需手动核对"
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
