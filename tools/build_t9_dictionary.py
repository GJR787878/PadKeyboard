#!/usr/bin/env python3
"""Build the bundled T9 (九宫格) dictionary for PadKeyboard from 雾凇拼音 (rime-ice).

Source (GPL-3.0, https://github.com/iDvel/rime-ice):
  - cn_dicts/8105.dict.yaml   常用字表 (《通用规范汉字表》+ 扩充，含词频)
  - cn_dicts/base.dict.yaml   基础词库 (两字词及以上，含拼音与词频)

The previous source (jieba's dict.txt) carried only ~30k words plus a lot of
mojibake single characters; 雾凇拼音's curated word list with corpus
frequencies gives far better candidates. `ext` and `tencent` are skipped: they
are large, unweighted (weight 100 for everything) tail vocabularies.

Output: AllyKeyboardCore/Sources/AllyKeyboardCore/Resources/t9_dictionary.txt
Each line is: <t9-digits>\t<word>\t<weight>

Usage:
  python3 tools/build_t9_dictionary.py /path/to/rime-ice [min_weight]
"""
import os
import re
import sys

CJK = re.compile(r"^[\u4e00-\u9fff]+$")

# Letters -> phone keypad digit (T9).
LETTER_DIGIT = {}
for letters, digit in (
    ("abc", "2"), ("def", "3"), ("ghi", "4"), ("jkl", "5"),
    ("mno", "6"), ("pqrs", "7"), ("tuv", "8"), ("wxyz", "9"),
):
    for ch in letters:
        LETTER_DIGIT[ch] = digit

# Keeping base words down to this frequency leaves ~370k entries (~9.5 MB).
# Lower weights are mostly rare names and compounds.
DEFAULT_MIN_WEIGHT = 100


def read_dict(path):
    """Yield (word, pinyin, weight) rows after the `...` header of a .dict.yaml."""
    in_body = False
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not in_body:
                if line == "...":
                    in_body = True
                continue
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 3:
                continue
            yield parts[0], parts[1], int(parts[2])


def digits_of_pinyin(py):
    out = []
    for ch in py:
        if ch == " ":
            continue
        d = LETTER_DIGIT.get(ch)
        if d is None:
            return None
        out.append(d)
    return "".join(out) or None


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "/tmp/rime-ice-main"
    min_weight = int(sys.argv[2]) if len(sys.argv) > 2 else DEFAULT_MIN_WEIGHT
    sources = [
        (os.path.join(root, "cn_dicts", "8105.dict.yaml"), 0),
        (os.path.join(root, "cn_dicts", "base.dict.yaml"), min_weight),
    ]

    best = {}  # (digits, word) -> weight
    for path, threshold in sources:
        for word, pinyin, weight in read_dict(path):
            if not CJK.match(word) or weight < threshold:
                continue
            digits = digits_of_pinyin(pinyin.lower())
            if not digits:
                continue
            key = (digits, word)
            if weight > best.get(key, 0):
                best[key] = weight

    lines = sorted(
        ((digits, word, weight) for (digits, word), weight in best.items()),
        key=lambda x: (-x[2], x[0], x[1]),
    )
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..",
                       "AllyKeyboardCore", "Sources", "AllyKeyboardCore",
                       "Resources", "t9_dictionary.txt")
    with open(out, "w", encoding="utf-8") as f:
        for digits, word, weight in lines:
            f.write(f"{digits}\t{word}\t{weight}\n")
    print(f"wrote {len(lines)} entries to {os.path.normpath(out)}")


if __name__ == "__main__":
    main()
