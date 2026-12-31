# Third-party notices

PadKeyboard's own source code is MIT (see [LICENSE](LICENSE)). It was originally forked from
**[AllyKeyboard](https://github.com/umkasanki/ally-keyboard)** © 2026 Oleg Tishkin, also MIT;
those parts remain under the original copyright and are acknowledged here with thanks.
Two bundled **data files** come from other projects and carry their own terms, separate from the
code.

## Upstream project — AllyKeyboard (MIT)

- **AllyKeyboard** — https://github.com/umkasanki/ally-keyboard — © 2026 Oleg Tishkin, MIT License.
- PadKeyboard started as a Chinese-input adaptation of AllyKeyboard (app shell, base layouts,
  suggestion engine, layout editor, FocusWatcher etc.). Names, icons, bundle artifacts and the
  added Chinese/T9 features are PadKeyboard's own; the inherited code keeps AllyKeyboard's MIT
  licence and copyright notice in [LICENSE](LICENSE).
- The app's About page and README credit AllyKeyboard as the original project.

## 九宫格 word list — `t9_dictionary.txt`

`PadKeyboardCore/Sources/PadKeyboardCore/Resources/t9_dictionary.txt`
(899,965 entries, built by `tools/build_t9_dictionary.py`).

| Source | Licence | Used for |
|---|---|---|
| [雾凇拼音 rime-ice](https://github.com/iDvel/rime-ice) — `cn_dicts/8105`, `base`, `ext`, `41448` | **GPL-3.0** | characters, words, pinyin, weights |
| [SUBTLEX-CH](https://www.ugent.be/pp/experimentele-psychologie/en/research/documents/subtlexch/subtlexchwc.zip) — Cai & Brysbaert (2010), *PLoS ONE* 5(6): e10729 | **CC BY 4.0** | spoken-frequency weights |

This file is a derivative of rime-ice and is therefore distributed under
**GPL-3.0**. That applies to the data file itself; the program that reads it
stays under MIT.

SUBTLEX-CH is used under CC BY 4.0. Citation for the frequency data:

> Cai, Q., & Brysbaert, M. (2010). SUBTLEX-CH: Chinese word and character
> frequencies based on film subtitles. *PLoS ONE*, 5(6), e10729.
> https://doi.org/10.1371/journal.pone.0010729

The weights are a blended, rescaled derivative of the two sources (see the
docstring of `tools/build_t9_dictionary.py` for the exact transform), not a
verbatim copy of either.

## 简→繁 table — `t9_traditional.txt`

`PadKeyboardCore/Sources/PadKeyboardCore/Resources/t9_traditional.txt`
(27,997 mappings) is generated from OpenCC's `s2t` tables.

| Source | Licence |
|---|---|
| [OpenCC](https://github.com/BYVoid/OpenCC) | **Apache-2.0** |
