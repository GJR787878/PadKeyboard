#!/usr/bin/env python3
"""Build the bundled T9 (九宫格) dictionary for PadKeyboard.

Sources
-------
雾凇拼音 (rime-ice, GPL-3.0, https://github.com/iDvel/rime-ice)
  cn_dicts/8105.dict.yaml    常用字表 (《通用规范汉字表》+ 扩充，含字频)
  cn_dicts/base.dict.yaml    基础词库 (两字词及以上，含拼音与词频)
  cn_dicts/ext.dict.yaml     扩展词库 (三字及以上，含拼音，权重统一 100)
  cn_dicts/41448.dict.yaml   大字表 (Unihan + 汉典，生僻字兜底，两列无权重)
  cn_dicts/tencent.dict.yaml 可选 (--with-tencent)：98 万词，无注音，
                             由 pypinyin 自动注音

SUBTLEX-CH (CC BY 4.0, Cai & Brysbaert 2010, PLoS ONE 5(6): e10729)
  影视字幕口语语料，9.9 万词，自带拼音与词频。用来校准权重：雾凇的权重
  来自书面语料，聊天场景的口语词偏弱。

Why the weights are blended
---------------------------
雾凇的权重是原始语料频次，跨度 1 ~ 19,260,817，直接用会让少数几个词
永远霸占候选栏（"外面" 权重 474,815 压过精确匹配的 "在哦" 950），乘法
形式的 exactMatchBoost 完全无效。这里把两个来源都压到 0~1 的对数尺度
再融合，量纲统一后加性偏置才有意义。

Output
------
AllyKeyboardCore/Sources/AllyKeyboardCore/Resources/t9_dictionary.txt
Each line is: <t9-digits>\t<word>\t<score>\t<pinyin>
  score  = 融合分 × 100000 (Int)，范围 0 ~ 100000
  pinyin = 空格分隔的无声调音节，用于显示拼音串与模糊音

Usage
-----
  python3 tools/build_t9_dictionary.py --rime /path/to/rime-ice
  python3 tools/build_t9_dictionary.py --download          # 自动下载到 /tmp
  python3 tools/build_t9_dictionary.py --rime DIR --subtlex FILE --with-tencent
"""
import argparse
import math
import os
import re
import urllib.request
import zipfile

CJK = re.compile(r"^[\u4e00-\u9fff]+$")
TONE = re.compile(r"[0-9]")

# Letters -> phone keypad digit (T9).
LETTER_DIGIT = {}
for letters, digit in (
    ("abc", "2"), ("def", "3"), ("ghi", "4"), ("jkl", "5"),
    ("mno", "6"), ("pqrs", "7"), ("tuv", "8"), ("wxyz", "9"),
):
    for ch in letters:
        LETTER_DIGIT[ch] = digit

# 雾凇权重上限：超过这个值的都是语料里的畸形频次（三国群英传 12345678、
# 江泽民 19260817、版权 13204281），不裁剪的话 log 之后仍然压过一切。
RIME_WEIGHT_CAP = 2_000_000

# 写进词库文件开头：别人拿到这个文件时应该知道它从哪来、受什么许可约束。
DICTIONARY_HEADER = """\
# 九宫格词库，由 tools/build_t9_dictionary.py 生成，请勿手工编辑。
# 来源：雾凇拼音 rime-ice（GPL-3.0，https://github.com/iDvel/rime-ice）
#       SUBTLEX-CH（CC BY 4.0，Cai & Brysbaert 2010，PLoS ONE 5(6): e10729）
# 本文件是 GPL-3.0 的衍生作品；程序代码仍为 MIT，详见 THIRD-PARTY-NOTICES.md。
# 每行：<九宫格数字>\\t<词>\\t<分数 0-100000>\\t<无声调拼音>
"""

# 融合系数。口语语料在聊天场景下更贴近实际使用，权重给到 0.35；
# 没出现在 SUBTLEX 里的词（书面语、专名）按 rime 分打折，避免被一刀切埋掉。
W_RIME = 0.65
W_SUBTLEX = 0.35
SUBTLEX_MISSING_PENALTY = 0.15

# 41448 大字表没有权重列：生僻字给一个刚好压过 0 的值，让它们永远排在
# 同 digits 的常用字后面，但仍然打得出。
RARE_CHAR_WEIGHT = 1

RIME_BASE = "https://raw.githubusercontent.com/iDvel/rime-ice/main/cn_dicts"
SUBTLEX_URL = ("https://www.ugent.be/pp/experimentele-psychologie/en/"
               "research/documents/subtlexch/subtlexch131210.zip")


def normalise_pinyin(py):
    """Space-separated toneless syllables, or None if it is not plain pinyin.

    Accepts 雾凇's `ni hao` and SUBTLEX's `wo3 men5` / `de5/di2/di4` (first
    reading of a polyphone).
    """
    py = py.split("/")[0]
    syllables = [TONE.sub("", s).strip().lower() for s in py.split()]
    syllables = [s for s in syllables if s]
    if not syllables:
        return None
    for s in syllables:
        if not s.isalpha() or not s.isascii():
            return None
    return " ".join(syllables)


def digits_of_pinyin(py):
    """T9 digits for a normalised pinyin string."""
    out = []
    for ch in py:
        if ch == " ":
            continue
        d = LETTER_DIGIT.get(ch)
        if d is None:
            return None
        out.append(d)
    return "".join(out) or None


def read_dict(path, default_weight=None):
    """Yield (word, pinyin, weight) rows after the `...` header of a .dict.yaml.

    A two-column table (`word<TAB>pinyin`) has no weights — the 41448 大字表 is
    one — and takes `default_weight`.
    """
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
            if len(parts) < 2:
                continue
            if len(parts) < 3:
                if default_weight is None:
                    continue
                yield parts[0], parts[1], default_weight
                continue
            try:
                weight = int(parts[2])
            except ValueError:
                continue
            yield parts[0], parts[1], weight


def read_subtlex(path):
    """Yield (word, pinyin, count) from the SUBTLEX-CH combined file.

    Columns: Word, Length, Pinyin, Pinyin.Input, WCount, ...  `Pinyin` carries
    the tones and every reading of a polyphone (`de5/di2/di4`); `Pinyin.Input`
    is the concatenated toneless input form.
    """
    with open(path, encoding="utf-8-sig") as f:
        header = f.readline()
        if not header.startswith("Word"):
            raise SystemExit(f"{path}: 不是 SUBTLEX-CH 合并文件")
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 5:
                continue
            try:
                count = int(parts[4])
            except ValueError:
                continue
            yield parts[0], parts[2], count


def download(dest):
    """Fetch rime-ice's cn_dicts and SUBTLEX-CH into `dest`, return the paths."""
    os.makedirs(dest, exist_ok=True)
    rime = os.path.join(dest, "rime-ice")
    os.makedirs(os.path.join(rime, "cn_dicts"), exist_ok=True)
    for name in ("8105", "base", "ext", "41448", "tencent"):
        url = f"{RIME_BASE}/{name}.dict.yaml"
        out = os.path.join(rime, "cn_dicts", f"{name}.dict.yaml")
        if os.path.exists(out):
            print(f"  已有 {name}.dict.yaml")
            continue
        print(f"  下载 {name}.dict.yaml …")
        urllib.request.urlretrieve(url, out)

    zip_path = os.path.join(dest, "subtlexch131210.zip")
    if not os.path.exists(zip_path):
        print("  下载 SUBTLEX-CH …")
        urllib.request.urlretrieve(SUBTLEX_URL, zip_path)
    subtlex = os.path.join(dest, "SUBTLEX_CH_131210_CE.utf8")
    if not os.path.exists(subtlex):
        with zipfile.ZipFile(zip_path) as z:
            z.extractall(dest)
    return rime, subtlex


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rime", help="rime-ice 仓库目录（含 cn_dicts/）")
    ap.add_argument("--subtlex", help="SUBTLEX_CH_131210_CE.utf8 路径")
    ap.add_argument("--download", metavar="DIR", nargs="?", const="/tmp/t9-sources",
                    help="自动下载数据源到该目录（默认 /tmp/t9-sources）")
    ap.add_argument("--with-tencent", action="store_true",
                    help="并入 tencent.dict.yaml（98 万词，pypinyin 自动注音，体积约 +30MB）")
    ap.add_argument("--out", help="输出路径（默认写入 Core 的 Resources）")
    args = ap.parse_args()

    rime, subtlex = args.rime, args.subtlex
    if args.download:
        rime, subtlex = download(args.download)
    if not rime:
        ap.error("需要 --rime DIR 或 --download")

    def dict_file(name):
        return os.path.join(rime, "cn_dicts", f"{name}.dict.yaml")

    # (digits, word) -> (权重, 拼音)。多音字同一 (digits, word) 取最大权重。
    entries = {}
    sources = [("8105", None), ("base", None), ("ext", None),
               ("41448", RARE_CHAR_WEIGHT)]
    for name, default_weight in sources:
        path = dict_file(name)
        if not os.path.exists(path):
            print(f"  跳过 {name}.dict.yaml（不存在）")
            continue
        n = 0
        for word, raw_pinyin, weight in read_dict(path, default_weight):
            if not CJK.match(word):
                continue
            pinyin = normalise_pinyin(raw_pinyin)
            if not pinyin:
                continue
            digits = digits_of_pinyin(pinyin)
            if not digits:
                continue
            key = (digits, word)
            if weight > entries.get(key, (0, ""))[0]:
                entries[key] = (weight, pinyin)
            n += 1
        print(f"  {name}.dict.yaml: {n} 条")

    if args.with_tencent:
        path = dict_file("tencent")
        if os.path.exists(path):
            from pypinyin import lazy_pinyin
            known = {w for _, w in entries}
            n = 0
            for word, _unused, _weight in read_dict(path, 100):
                if not CJK.match(word) or word in known:
                    continue
                pinyin = normalise_pinyin(" ".join(lazy_pinyin(word)))
                if not pinyin:
                    continue
                digits = digits_of_pinyin(pinyin)
                if not digits:
                    continue
                entries[(digits, word)] = (100, pinyin)
                known.add(word)
                n += 1
            print(f"  tencent.dict.yaml: 新增 {n} 条（pypinyin 注音）")

    print(f"词条合计 {len(entries)}")

    # SUBTLEX-CH 口语频次。
    spoken = {}
    if subtlex and os.path.exists(subtlex):
        for word, raw_pinyin, count in read_subtlex(subtlex):
            if not CJK.match(word):
                continue
            pinyin = normalise_pinyin(raw_pinyin)
            if not pinyin:
                continue
            digits = digits_of_pinyin(pinyin)
            if not digits:
                continue
            key = (digits, word)
            if count > spoken.get(key, 0):
                spoken[key] = count
        print(f"  SUBTLEX-CH: {len(spoken)} 条口语频次")
    else:
        print("  未提供 SUBTLEX-CH，仅用雾凇权重")

    # 融合：两个来源各自压到 0~1 的对数尺度。
    log_cap = math.log10(RIME_WEIGHT_CAP)
    max_spoken = max(spoken.values(), default=1)
    log_spoken = math.log10(1 + max_spoken)

    scored = []
    for (digits, word), (weight, pinyin) in entries.items():
        rime_score = math.log10(min(max(weight, 1), RIME_WEIGHT_CAP)) / log_cap
        count = spoken.get((digits, word))
        if count:
            spoken_score = math.log10(1 + count) / log_spoken
        else:
            spoken_score = max(rime_score - SUBTLEX_MISSING_PENALTY, 0.0)
        score = W_RIME * rime_score + W_SUBTLEX * spoken_score
        scored.append((digits, word, score, pinyin))

    # 分数降序；同分按 digits、word 排，保证构建可复现。
    scored.sort(key=lambda x: (-x[2], x[0], x[1]))

    out = args.out or os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..",
        "AllyKeyboardCore", "Sources", "AllyKeyboardCore",
        "Resources", "t9_dictionary.txt")
    os.makedirs(os.path.dirname(os.path.normpath(out)), exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        f.write(DICTIONARY_HEADER)
        for digits, word, score, pinyin in scored:
            f.write(f"{digits}\t{word}\t{int(round(score * 100000))}\t{pinyin}\n")

    size = os.path.getsize(out) / 1048576
    print(f"wrote {len(scored)} entries ({size:.1f} MB) to {os.path.normpath(out)}")


if __name__ == "__main__":
    main()
