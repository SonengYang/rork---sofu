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
