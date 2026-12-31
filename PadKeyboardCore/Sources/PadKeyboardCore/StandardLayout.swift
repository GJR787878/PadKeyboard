//
//  StandardLayout.swift
//  PadKeyboardCore
//
//  The built-in layouts, as data: their factory definitions. A user may edit
//  their copy of either; these stay the originals that "Reset to factory"
//  brings back. Pinned key for key by KeyboardLayoutTests — change them only
//  on purpose.
//
//  Extended is the keyboard as it was built for its first user; Standard, the
//  default for everyone else, leaves out what would puzzle most people: the
//  input-language key, and the Home / Page Up / Page Down / End column, which
//  behaves the Windows way (2026-11-14, the author's call). Standard
//  Multilingual keeps the language key for those who type in more than one
//  language, and leaves out the screenshot key instead.
//

import Foundation

extension KeyboardLayout {

    /// Fixed, so the built-in layouts are recognised across launches and files.
    public static let standardID = UUID(uuidString: "00000000-0000-0000-0000-00000000A11E")!
    public static let extendedID = UUID(uuidString: "00000000-0000-0000-0000-00000000E77D")!
    public static let standardMultilingualID = UUID(uuidString: "00000000-0000-0000-0000-0000000A11E2")!
    /// The 九宫格 (T9) layout: phone-style digits that type Chinese through
    /// `T9Engine`, driven by the keyboard itself rather than the system IME.
    public static let nineKeyID = UUID(uuidString: "00000000-0000-0000-0000-000000009A9E")!
    /// The 26-key pinyin layout: qwerty letters that compose pinyin through
    /// `PinyinSession` and the same dictionary the 九宫格 uses.
    public static let pinyin26ID = UUID(uuidString: "00000000-0000-0000-0000-000000026026")!
    /// The symbols page the 九宫格 and the 123 page open (`Command.symbolPage`).
    public static let symbolKeyID = UUID(uuidString: "00000000-0000-0000-0000-0000000A5B01")!
    /// The 123 page the 九宫格 and the symbols page open (`Command.numberPage`).
    public static let numberPageID = UUID(uuidString: "00000000-0000-0000-0000-0000000E1234")!

    /// The built-ins, default first.
    public static let accessibilityKeyboardID = UUID(uuidString: "00000000-0000-0000-0000-0000000ACCE5")!
    public static let builtIns: [KeyboardLayout] = [standard, standardMultilingual, extended,
                                                    accessibilityKeyboard(id: accessibilityKeyboardID), nineKey,
                                                    pinyin26, symbolKey, numberPage]

    public var isBuiltIn: Bool { KeyboardLayout.builtIns.contains { $0.id == id } }

    public static func builtIn(id: UUID) -> KeyboardLayout? { builtIns.first { $0.id == id } }

    /// Every key of the full keyboard.
    public static let extended = KeyboardLayout(id: extendedID, name: "Extended", rows: [
        functionRow, numberRow, qwertyRow, asdfRow, zxcvRow, bottomRow,
    ])

    /// The default: Extended without the language key and the Windows-style
    /// page column.
    public static let standard = leaner(leaving: [.command(.languageSwitch)],
                                        id: standardID, name: "Standard")

    /// The compact geometry the 九宫格, its 26-key pair and the 符号 / 123
    /// pages share, so switching between them never resizes the window: at
    /// 100% (scale 1.2) the window comes out about 287 × 244 pt, the floating
    /// phone keyboard of a tablet.
    static let compactGeometry: Geometry = {
        var g = Geometry()
        g.keyWidth = 20
        g.keyHeight = 33.9
        g.keySpacing = 3
        g.rowSpacing = 3
        g.padding = 6
        return g
    }()

    /// The 26-key pair of the 九宫格: ten columns, qwerty with a short home
    /// row, and a bottom row of 123, the punctuation a chat is made of
    /// (， . , ?), Space, 中/英 and the green 搜索. Same geometry as the 九宫格,
    /// so the window keeps its size when 中/英 switches between the two.
    /// This one is the English side of that pair; `pinyin26` has the same
    /// keys under its own id and feeds them to `PinyinSession` instead.
    public static let standardMultilingual: KeyboardLayout =
        compactQwerty(id: standardMultilingualID, name: "Standard Multilingual")

    /// The 26-key pinyin layout: the same compact qwerty as the 九宫格's
    /// English pair, but every letter key composes pinyin and the candidate
    /// strip picks the Chinese word.
    public static let pinyin26: KeyboardLayout =
        compactQwerty(id: pinyin26ID, name: "26键拼音")

    private static func compactQwerty(id: UUID, name: String) -> KeyboardLayout {
        func letter(_ id: String) -> KeySpec {
            KeySpec(.character(id), label: id.lowercased(), fontScale: 0.78)
        }
        let top = "QWERTYUIOP".map { letter(String($0)) }
        let home: [KeySpec] = [KeySpec(.spacer, width: 0.5)]
            + "ASDFGHJKL".map { letter(String($0)) } + [KeySpec(.spacer, width: 0.5)]
        let bottom: [KeySpec] = [
            KeySpec(.modifier(.shift), icon: "shift", width: 1.5, fontScale: 0.9),
        ] + "ZXCVBNM".map { letter(String($0)) } + [
            KeySpec(.key(.backspace), icon: "delete.backward", width: 1.5, fontScale: 0.9),
        ]
        // Every row here is 10 key widths wide, and this one has to stay so:
        // `sharedQwertySize` in the app takes the window size from this layout
        // and the 九宫格 stretches to fill it, so a row that sums to anything
        // else would resize the window on every 中/英 switch.
        //
        // The full-width comma was the only punctuation on the row, which left
        // English typing a trip to the 符号 page for every sentence end. The
        // ASCII full stop, comma and question mark join it; Space gives up the
        // width (3.8 → 2.45) and stays the widest key on the row.
        let last: [KeySpec] = [
            KeySpec(.command(.numberPage), label: "123", width: 1.4, fontScale: 0.7),
            KeySpec(.literal("，"), label: "，", width: 0.7, fontScale: 0.85),
            KeySpec(.literal("."), label: ".", width: 0.7, fontScale: 0.9),
            KeySpec(.literal(","), label: ",", width: 0.7, fontScale: 0.9),
            KeySpec(.literal("?"), label: "?", width: 0.7, fontScale: 0.9),
            KeySpec(.key(.space), label: "空格", width: 2.45, fontScale: 0.62),
            KeySpec(.command(.languageSwitch), label: "中英", width: 1.15, fontScale: 0.56),
            KeySpec(.key(.returnKey), label: "搜索", width: 2.2, fontScale: 0.72, colored: true),
        ]
        return KeyboardLayout(id: id, name: name,
                              rows: [top, home, bottom, last], geometry: compactGeometry)
    }

    /// The 符号 page: three rows of symbols and a bottom row that goes back
    /// (green ← 返回), to the 123 page, Space, 中/英 and Return. The symbols
    /// live here; the 123 page keeps only the four of its left column (@ % - +)
    /// and its full stop.
    public static let symbolKey: KeyboardLayout = {
        func sym(_ s: String) -> KeySpec { KeySpec(.literal(s), label: s, fontScale: 0.85) }
        return KeyboardLayout(id: symbolKeyID, name: "符号", rows: [
            ["#", "$", "%", "&", "*", "+", "-", "@", "(", ")"].map(sym),
            ["¥", "£", "€", "《", "》", "「", "」", "\u{201C}", "\u{201D}", "；"].map(sym),
            [KeySpec(.command(.numberPage), label: "123", width: 1.5, fontScale: 0.7)]
                + ["。", "，", "、", "？", "！", "…", "："].map(sym)
                + [KeySpec(.key(.backspace), icon: "delete.backward", width: 1.5, fontScale: 0.85)],
            [KeySpec(.command(.returnFromPage), label: "← 返回", width: 2.0, fontScale: 0.7, colored: true),
             KeySpec(.command(.numberPage), label: "123", width: 1.5, fontScale: 0.7),
             KeySpec(.key(.space), label: "空格", width: 3.5, fontScale: 0.62),
             KeySpec(.command(.languageSwitch), label: "中英", width: 1.5, fontScale: 0.56),
             KeySpec(.key(.returnKey), icon: "return", width: 1.5, fontScale: 0.9)],
        ], geometry: compactGeometry)
    }()

    /// The 123 page, laid out like the numeric keyboard of 墨迹输入法: a narrow
    /// column of scrollable symbols on the left, the digits 1–9 in a 3×3 grid,
    /// and ⌫ / 空格 down the right side, with one tall 换行 filling the last
    /// two right-hand cells. The bottom row: 符号 | 返回 | 0 | . | (换行).
    ///
    /// The side columns are 1.82 and the digit columns 2.12 key widths:
    /// 1.82×2 + 2.12×3 = 10 — the width the 符号 page and the 九宫格 fill, so
    /// the window does not change size on the way in. The three left-hand
    /// places over rows 1–3 are empty spacers here: the app overlays a
    /// vertically scrollable symbol column (`numberPageSymbols`) over them.
    public static let numberPageSymbols: [String] = [
        "@", "%", "-", "+", "/", "*", "#", "&", "=", "(", ")", "~", "_", "\"", "'", "\\",
    ]

    public static let numberPage: KeyboardLayout = {
        let side = 1.82, digitWidth = 2.12
        func digit(_ s: String) -> KeySpec { KeySpec(.literal(s), label: s, width: digitWidth, fontScale: 1.0) }
        return KeyboardLayout(id: numberPageID, name: "123", rows: [
            [KeySpec(.spacer, width: side), digit("1"), digit("2"), digit("3"),
             KeySpec(.key(.backspace), icon: "delete.backward", width: side, fontScale: 0.9)],
            [KeySpec(.spacer, width: side), digit("4"), digit("5"), digit("6"),
             KeySpec(.key(.space), label: "空格", width: side, fontScale: 0.62)],
            [KeySpec(.spacer, width: side), digit("7"), digit("8"), digit("9"),
             KeySpec(.key(.returnKey), label: "换行", width: side, fontScale: 0.72,
                     rowSpan: 2)],
            [KeySpec(.command(.symbolPage), label: "符号", width: side, fontScale: 0.62),
             KeySpec(.command(.returnFromPage), label: "返回", width: digitWidth, fontScale: 0.66),
             digit("0"),
             KeySpec(.literal("."), label: ".", width: digitWidth, fontScale: 1.0),
             KeySpec(.spacer, width: side)],
        ], geometry: compactGeometry)
    }()

    /// The 九宫格 (T9) keyboard, as the floating phone keyboard of a tablet:
    /// a scrollable column of punctuation on the left, ABC…WXYZ on 2–9, ⌫ and
    /// 重输 on the right, and a tall green 搜索 standing over the last two
    /// rows. 重输 drops the composing digits and their candidate bar.
    /// The bottom row: 符号, 123, 空格, 中/英. Its digit keys type Chinese
    /// through `T9Engine` (wired in ViewController), not the digits themselves.
    /// The left column's three punctuation places are spacers here; the app
    /// overlays a vertically scrollable symbol column (`nineKeySymbols`).
    public static let nineKeySymbols: [String] = [
        "，", "。", "？", "！", "、", "：", "；", "…", "“", "”", "（", "）", "《", "》", "￥",
    ]

    public static let nineKey: KeyboardLayout = {
        func t9(_ digit: String, _ letters: String, _ scale: Double) -> KeySpec {
            KeySpec(.character(digit), label: letters, fontScale: scale)
        }
        return KeyboardLayout(id: nineKeyID, name: "九宫格", rows: [
            [KeySpec(.spacer, width: 0.85), KeySpec(.command(.symbolPage), label: "@#", fontScale: 0.72),
             t9("2", "ABC", 0.72), t9("3", "DEF", 0.72),
             KeySpec(.key(.backspace), icon: "delete.backward", width: 0.85, fontScale: 0.9)],
            [KeySpec(.spacer, width: 0.85), t9("4", "GHI", 0.72), t9("5", "JKL", 0.72), t9("6", "MNO", 0.72),
             KeySpec(.command(.clearComposing), label: "重输", width: 0.85, fontScale: 0.62)],
            [KeySpec(.spacer, width: 0.85), t9("7", "PQRS", 0.6), t9("8", "TUV", 0.72), t9("9", "WXYZ", 0.66),
             KeySpec(.key(.returnKey), label: "搜索", width: 0.85, fontScale: 0.66,
                     colored: true, rowSpan: 2)],
            [KeySpec(.command(.symbolPage), label: "符号", width: 0.85, fontScale: 0.62),
             KeySpec(.command(.numberPage), label: "123", width: 0.85, fontScale: 0.7),
             KeySpec(.key(.space), label: "空格", width: 1.3, fontScale: 0.62),
             KeySpec(.command(.languageSwitch), label: "中英", width: 0.85, fontScale: 0.56),
             KeySpec(.spacer, width: 0.85)],
        ], geometry: compactGeometry)
    }()

    /// Extended without the Windows-style page column and one more key of the
    /// top row. Space gives up the one key's width that leaves the other rows,
    /// so the bottom row stays as wide as they are; and Translate moves in
    /// front of the arrows, which would otherwise slide left under the
    /// narrower Space and leave ↑ above → instead of ↓.
    private static func leaner(leaving topRowKey: Set<KeyAction>, id: UUID, name: String) -> KeyboardLayout {
        let left = topRowKey.union([.key(.home), .key(.pageUp), .key(.pageDown), .key(.end)])
        var rows = extended.rows.map { row in
            row.filter { !left.contains($0.action) }.map { key -> KeySpec in
                var key = key
                if key.action == .key(.space) { key.width -= 1 }
                return key
            }
        }
        var bottom = rows[rows.count - 1]
        if let t = bottom.firstIndex(where: { $0.action == .command(.translate) }),
           let arrows = bottom.firstIndex(where: { $0.action == .key(.arrowLeft) }) {
            bottom.insert(bottom.remove(at: t), at: arrows)
        }
        rows[rows.count - 1] = bottom
        return KeyboardLayout(id: id, name: name, rows: rows)
    }

    // Shorthands for the rows below.
    private static func ch(_ id: String, _ label: String? = nil, secondary: String? = nil) -> KeySpec {
        KeySpec(.character(id), label: label, secondary: secondary)
    }
    private static func lit(_ text: String) -> KeySpec { KeySpec(.literal(text), label: text) }
    private static func shortcut(_ name: String, icon: String) -> KeySpec {
        KeySpec(.shortcut(Shortcut.named(name)!), icon: icon, fontScale: 0.85, colored: true)
    }

    private static let functionRow: [KeySpec] = [
        KeySpec(.key(.escape), label: "Esc", width: 1.5, fontScale: 0.7),
        KeySpec(.command(.phrases), icon: "list.bullet"),
        KeySpec(.command(.appSwitcher), icon: "square.grid.2x2"),
        KeySpec(.command(.screenshot), icon: "camera"),
        lit("@"), lit("!"), lit("?"), lit("."), lit(","), lit("-"), lit("+"), lit("="),
        KeySpec(.media(.mute), icon: "volume-off-icon", fontScale: 0.95, colored: true),
        KeySpec(.media(.volumeDown), icon: "volume-down-icon", fontScale: 1.08, colored: true),
        KeySpec(.media(.volumeUp), icon: "volume-up-icon", fontScale: 0.95, colored: true),
        KeySpec(.command(.languageSwitch), label: "\u{1F1FA}\u{1F1F8}", fontScale: 1.5),   // the flag, replaced at run time
    ]

    private static let numberRow: [KeySpec] = [
        ch("`", "~", secondary: "`"),
        ch("1", secondary: "!"), ch("2", secondary: "@"), ch("3", secondary: "#"),
        ch("4", secondary: "$"), ch("5", secondary: "%"), ch("6", secondary: "^"),
        ch("7", secondary: "&"), ch("8", secondary: "*"), ch("9", secondary: "("),
        ch("0", secondary: ")"), ch("-", secondary: "_"), ch("=", secondary: "+"),
        KeySpec(.key(.backspace), icon: "delete.backward", width: 1.5, fontScale: 1.25),
        KeySpec(.key(.home), label: "Home", fontScale: 0.7),
        shortcut("Cmd+C", icon: "copy-icon"),
    ]

    private static let qwertyRow: [KeySpec] = [
        KeySpec(.key(.tab), label: "Tab", width: 1.5, fontScale: 0.7),
        ch("Q", "q"), ch("W", "w"), ch("E", "e"), ch("R", "r"), ch("T", "t"),
        ch("Y", "y"), ch("U", "u"), ch("I", "i"), ch("O", "o"), ch("P", "p"),
        ch("[", secondary: "{"), ch("]", secondary: "}"), ch("\\", secondary: "|"),
        KeySpec(.key(.pageUp), label: "Up", fontScale: 0.7),
        shortcut("Cmd+X", icon: "cut-icon"),
    ]

    private static let asdfRow: [KeySpec] = [
        KeySpec(.modifier(.capsLock), label: "Caps", width: 1.75, fontScale: 0.7),
        ch("A", "a"), ch("S", "s"), ch("D", "d"), ch("F", "f"), ch("G", "g"),
        ch("H", "h"), ch("J", "j"), ch("K", "k"), ch("L", "l"),
        ch(";", secondary: ":"), ch("'", secondary: "\""),
        KeySpec(.key(.returnKey), icon: "return", width: 1.75),
        KeySpec(.key(.pageDown), label: "Down", fontScale: 0.7),
        shortcut("Cmd+V", icon: "paste-icon"),
    ]

    private static let zxcvRow: [KeySpec] = [
        KeySpec(.modifier(.shift), icon: "shift", width: 2.25),
        ch("Z", "z"), ch("X", "x"), ch("C", "c"), ch("V", "v"),
        ch("B", "b"), ch("N", "n"), ch("M", "m"),
        ch(",", secondary: "<"), ch(".", secondary: ">"), ch("/", secondary: "?"),
        KeySpec(.modifier(.shift), icon: "shift", width: 1.25),
        KeySpec(.key(.arrowUp), icon: "arrow.up"),
        KeySpec(.key(.end), label: "End", fontScale: 0.7),
        shortcut("Cmd+Z", icon: "undo-icon"),
    ]

    private static let bottomRow: [KeySpec] = [
        KeySpec(.modifier(.control), label: "^", width: 1.5),
        KeySpec(.modifier(.option), label: "\u{2325}", width: 1.5),
        KeySpec(.modifier(.command), label: "\u{2318}", width: 1.5),
        KeySpec(.key(.space), label: "", width: 5),
        // A second ⌘ in place of Del (see ViewController's history).
        KeySpec(.modifier(.command), label: "\u{2318}", width: 1.5),
        KeySpec(.command(.hideKeyboard), icon: "keyboard-glyph", width: 1.5),
        KeySpec(.key(.arrowLeft), icon: "arrow.left"),
        KeySpec(.key(.arrowDown), icon: "arrow.down"),
        KeySpec(.key(.arrowRight), icon: "arrow.right"),
        KeySpec(.command(.translate), icon: "translate-icon", fontScale: 0.85, colored: true),
    ]
}
