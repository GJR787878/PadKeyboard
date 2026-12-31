<h1 align="center">PadKeyboard</h1>

<p align="center">
  A native macOS <b>floating on-screen keyboard</b> for tablets running macOS — with a phone-style
  T9 (九宫格) Chinese keyboard, a compact floating layout, and full touch/mouse support.
</p>

> **中文说明见 [README.zh-CN.md](README.zh-CN.md)。** That file is the authoritative, detailed
> documentation for the features added in this project (Chinese input, T9 keyboard, floating layouts,
> changelog and install steps).

PadKeyboard started as a fork of [AllyKeyboard](https://github.com/umkasanki/ally-keyboard) (MIT,
© Oleg Tishkin) adapted for Chinese input on macOS tablets (e.g. `yzddmr6/onepluspad-2pro-macos`).
It has since been renamed and re-branded as its own project: its own app name, icon, Swift module
(`PadKeyboardCore`), bundle artifacts and release pipeline. The original copyright and license apply
to the parts inherited from AllyKeyboard; see [LICENSE](LICENSE) and
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Highlights

- **九宫格 T9 Chinese input** — 2–9 pinyin keypad with a ~900k-entry sentence-aware lexicon
  (from 雾凇拼音 rime-ice, tuned with SUBTLEX-CH frequencies), traditional Chinese output,
  user word-frequency learning and fuzzy pinyin. The typed pinyin string is always shown in the
  candidate strip, even for incomplete or nonsensical input.
- **26-key pinyin (v2.8)** — built-in 26-key pinyin layout sharing the same lexicon and learned
  words; switch between 9-key and 26-key pinyin from the top bar, the Layout menu or Settings.
- **Phone-style floating keyboard** — compact floating panel shared by the 9-key, 26-key,
  symbol and 123 layouts; horizontal candidate bar; emoji picker; retype and search keys.
- **Built for touch on tablets** — direct-touch key press and drag support, floating launcher,
  one big collapse button, drag-to-move.
- **Auto show on focus** — optionally pops up when a text field gains focus (Accessibility API +
  focus polling), with a whitelist/blacklist to avoid unwanted pop-ups.
- **Full Chinese UI** — settings window, menu bar, context menus and themes localised.
- **Everything from AllyKeyboard** — never steals focus, sticky modifiers, suggestion balloon,
  click-only layout editor, app switcher, translate, screenshot, media keys, login item.

## Install (from Releases)

1. Download `PadKeyboard-<version>.dmg` (or `.zip`) from this repository's Releases and drag
   `PadKeyboard.app` into Applications.
2. The build is ad-hoc / self-signed by GitHub Actions, so Gatekeeper blocks the first launch:
   go to **System Settings → Privacy & Security → Open Anyway**, or run:
   ```sh
   sudo xattr -dr com.apple.quarantine /Applications/PadKeyboard.app
   open /Applications/PadKeyboard.app
   ```
3. Enable **PadKeyboard** in System Settings → Privacy & Security → Accessibility, then restart it.
4. Menu-bar icon: left click shows/hides the keyboard, right click opens the menu.

**Upgrading from AllyKeyboard:** the bundle ID is unchanged (`com.gjr787878.padkeyboard`), so the
new app replaces the old one in place. On first launch PadKeyboard automatically migrates
`~/Library/Application Support/AllyKeyboard` (custom layouts, learned words, phrases) to
`~/Library/Application Support/PadKeyboard`.

## Build

Requires macOS 26+ and Xcode (GitHub Actions `macos-latest` works):

```sh
xcodebuild -project PadKeyboard/PadKeyboard.xcodeproj -scheme PadKeyboard \
  -configuration Release -derivedDataPath build build
swift test --package-path PadKeyboardCore
```

Pushing a `v*` tag triggers `.github/workflows/release.yml` to build `PadKeyboard-<version>.dmg`
and `.zip` and publish a GitHub Release. Pushes to `main` run `.github/workflows/build-check.yml`.

Project layout:

```
PadKeyboard/          — the macOS app (Swift, AppKit)
PadKeyboardCore/      — platform-independent logic + unit tests (SwiftPM)
tools/                — signing/build scripts, T9 dictionary builder, icon generator (make-icon.py)
icons/                — generated 1024px icon preview
docs/                 — installation guide, layouts guide
```

## Credits & License

- Originally forked from **[AllyKeyboard](https://github.com/umkasanki/ally-keyboard)** by
  Oleg Tishkin (MIT). Thanks for the solid foundation.
- Inspired by [Hot Virtual Keyboard](https://hot-virtual-keyboard.com/).
- T9 lexicon derived from 雾凇拼音 rime-ice (GPL-3.0), SUBTLEX-CH (CC BY 4.0) and OpenCC
  (Apache-2.0); see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

Licensed under the [MIT License](LICENSE).
