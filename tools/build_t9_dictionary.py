#!/usr/bin/env python3
"""Build the bundled T9 (九宫格) dictionary for PadKeyboard.

Sources:
  - jieba's dict.txt (MIT) for word frequencies
        https://github.com/fxsjy/jieba/blob/master/jieba/dict.txt
  - pypinyin (MIT) for the pinyin of each word
        https://github.com/mozillazg/python-pinyin

Output: AllyKeyboardCore/Sources/AllyKeyboardCore/Resources/t9_dictionary.txt
Each line is: <t9-digits>\t<word>\t<weight>

Usage:
  python3 tools/build_t9_dictionary.py /path/to/jieba/dict.txt
"""
import re
import sys
from collections import defaultdict

from pypinyin import Style, lazy_pinyin, pinyin

# Letters -> phone keypad digit (T9).
LETTER_DIGIT = {}
for letters, digit in (
    ("abc", "2"), ("def", "3"), ("ghi", "4"), ("jkl", "5"),
    ("mno", "6"), ("pqrs", "7"), ("tuv", "8"), ("wxyz", "9"),
):
    for ch in letters:
        LETTER_DIGIT[ch] = digit

CJK = re.compile(r"^[\u4e00-\u9fff]+$")

# Words of each length to keep: the minimum jieba frequency. The old cut kept
# only the top 16k/7k/7k words, which left ordinary nouns and names out;
# these thresholds pull in ~105k more words (2–5 characters) for ~2.8 MB.
KEEP = {2: 5, 3: 5, 4: 5, 5: 10}


def digits_of_pinyin(py):
    out = []
    for ch in py.lower():
        d = LETTER_DIGIT.get(ch)
        if d is None:
            return None
        out.append(d)
    return "".join(out) if out else None


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "/tmp/jieba_dict.txt"
    words = []
    singles = []
    with open(src, encoding="utf-8") as f:
        for line in f:
            parts = line.split()
            if len(parts) < 2:
                continue
            word, freq = parts[0], int(parts[1])
            if not CJK.match(word):
                continue
            if len(word) == 1:
                singles.append((word, freq))
            elif len(word) in KEEP and freq >= KEEP[len(word)]:
                words.append((word, freq))

    best = {}  # (digits, word) -> weight

    def add(digits, word, weight):
        if not digits:
            return
        key = (digits, word)
        if weight > best.get(key, 0):
            best[key] = weight

    # Single characters: every reading (heteronym) gets its own digit code,
    # so 长 can be found both as chang (24264) and zhang (94264).
    for word, freq in singles:
        readings = pinyin(word, style=Style.NORMAL, heteronym=True)
        for py in readings[0] if readings else []:
            add(digits_of_pinyin(py), word, freq)

    # Words of each length, kept by frequency threshold.
    for length in KEEP:
        group = sorted((w for w in words if len(w[0]) == length), key=lambda x: -x[1])
        for word, freq in group:
            syllables = lazy_pinyin(word, style=Style.NORMAL)
            if any(not re.match(r"^[a-z]+$", s) for s in syllables):
                continue
            add("".join(digits_of_pinyin(s) for s in syllables), word, freq)

    lines = sorted(
        ((digits, word, weight) for (digits, word), weight in best.items()),
        key=lambda x: (-x[2], x[0], x[1]),
    )
    out = sys.argv[2] if len(sys.argv) > 2 else (
        "AllyKeyboardCore/Sources/AllyKeyboardCore/Resources/t9_dictionary.txt")
    with open(out, "w", encoding="utf-8") as f:
        for digits, word, weight in lines:
            f.write(f"{digits}\t{word}\t{weight}\n")
    print(f"wrote {len(lines)} entries to {out}")


if __name__ == "__main__":
    main()
