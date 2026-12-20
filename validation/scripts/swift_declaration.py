"""Shared extraction for the offline Swift probes."""
import re


def declaration(source, prefix):
    # These declarations close at their original indentation. Fail on source drift.
    matches = list(re.finditer(r"^" + re.escape(prefix) + r".*?^" +
                               " " * (len(prefix) - len(prefix.lstrip())) + r"}$",
                               source, re.MULTILINE | re.DOTALL))
    if len(matches) != 1:
        raise ValueError(f"Expected one declaration for {prefix!r}")
    return matches[0].group()


def one_line(source, name):
    [line] = [line for line in source.splitlines() if "static func " + name + "(" in line]
    assert line.endswith("}")
    return line


def bottom_length_rules(engine):
    """Use App category cases and slot/group mapping without the recognition UI."""
    kinds = (engine / "GarmentKind.swift").read_text()
    attrs = (engine / "ItemAttrs.swift").read_text()
    return "\n".join([
        "enum WardrobeGroup {", next(l for l in kinds.splitlines() if l.startswith("    case tops,")), "}",
        kinds[kinds.index("enum GarmentKind:"):kinds.index("    var keywords:")], "}",
        "extension ItemAttrs {", declaration(attrs, "    static func bottomKind("),
        declaration(attrs, "    static func matchesTabooTag("),
        declaration(attrs, "    static func isPants("), one_line(attrs, "isShorts"), "}"
    ])
