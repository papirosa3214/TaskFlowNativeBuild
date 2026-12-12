#!/usr/bin/env python3
"""A Markdown chat table cannot add a second vertical scroller."""
import argparse
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
root = parser.parse_args().root
source = (root / "Sources/Chat/Output/RoleReplyMarkdown.swift").read_text()
table = source.split("struct ChatTableView: View {", 1)[1]
table = table.split("private func headerRow", 1)[0]
assert re.findall(r"ScrollView\(\.(\w+)", table) == ["horizontal"], "Only horizontal scrolling belongs to the table"
assert "frame(height:" not in table and "maxHeight" not in table, "Rows must contribute their full intrinsic height"
assert re.search(r"ScrollView\(\.horizontal[^\n]*\{\s*VStack[^\n]*\{\s*headerRow\(widths, grid: grid\)\s*ForEach", table), "Header and rows share a horizontal track"
assert ".fixedSize(horizontal: false, vertical: true)" in table, "Do not compress the rows in the horizontal viewport"
assert ".scrollBounceBehavior(.basedOnSize, axes: [.horizontal])" in table, "Fitting tables must not bounce horizontally"
assert ".frame(idealHeight: cachedHeight)" in table and "heightCache = ParsedValueCache" in table, "Keep natural height as a cache hint, not a viewport cap"
print("6 Markdown table scroll checks passed")
