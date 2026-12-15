import AppKit

@MainActor
enum MarkdownAttributeStyler {
    enum Constants {
        static let headingScales: [CGFloat] = [1.5, 1.4, 1.3, 1.2, 1.1, 1.05]
        static let headingMarkerAlpha: CGFloat = 0.4
        static let headingColorStrengths: [CGFloat] = [1, 0.5, 0, 0, 0, 0]
    }

    static func applyFenceStyling(
        textStorage: NSTextStorage,
        text: NSString,
        fences: [MarkdownSyntaxHighlighter.FenceBlock],
        targetRange: NSRange,
        theme: SyntaxTheme
    ) {
        var index = MarkdownFenceCache.firstFenceIndex(intersectingOrAfter: targetRange.location, fences: fences)
        while index < fences.count, fences[index].openingLineRange.location < targetRange.upperBound {
            let fence = fences[index]
            index += 1
            guard fence.totalRange.intersects(targetRange) else { continue }

            if fence.contentRange.length > 0 {
                let backgroundRange = NSIntersectionRange(fence.contentRange, targetRange)
                if backgroundRange.length > 0 {
                    textStorage.applyBackgroundColor(theme.color(for: .codeBlockBackground), range: backgroundRange)
                }
            }

            if let openingRange = MarkdownFenceCache.visibleLineContentsRange(for: fence.openingLineRange, text: text),
               openingRange.intersects(targetRange) {
                textStorage.applyForegroundColor(theme.color(for: .codeFence), range: openingRange)
            }

            if let closingLineRange = fence.closingLineRange,
               let closingRange = MarkdownFenceCache.visibleLineContentsRange(for: closingLineRange, text: text),
               closingRange.intersects(targetRange) {
                textStorage.applyForegroundColor(theme.color(for: .codeFence), range: closingRange)
            }
        }
    }

    static func applyLineStyles(
        _ styles: [MarkdownSyntaxHighlighter.LineStyle],
        textStorage: NSTextStorage,
        baseFont: NSFont,
        theme: SyntaxTheme
    ) {
        let headingFont = EditorFontResolver.boldVariant(of: baseFont)
        for style in styles {
            switch style.kind {
            case .color(.headingMarker):
                textStorage.applyForegroundColor(theme.headingMarker.withAlphaComponent(Constants.headingMarkerAlpha), range: style.range)
            case .color(let role):
                textStorage.applyForegroundColor(theme.color(for: role), range: style.range)
            case .headingText(let level):
                textStorage.applyForegroundColor(Self.headingTextColor(for: level, theme: theme), range: style.range)
            case .headingFont(let level):
                let font = NSFontManager.shared.convert(headingFont, toSize: baseFont.pointSize * Constants.headingScales[level - 1])
                textStorage.applyFont(font, range: style.range)
            }
        }
    }

    static func applyInlineDecorations(
        _ tokens: [TreeSitterHighlightWork.Token],
        to textStorage: NSTextStorage,
        in targetRange: NSRange,
        baseFont: NSFont,
        theme: SyntaxTheme
    ) {
        let source = textStorage.string as NSString
        var variants: [MarkdownInlineDecoration: [NSFont: NSFont]] = [:]
        for token in tokens {
            if case .color(.emphasisMarker) = token.style {
                textStorage.applyForegroundColor(theme.emphasisMarker, range: NSIntersectionRange(token.range, targetRange))
                continue
            }
            guard case .markdownDecoration(let decoration) = token.style,
                  let contentRange = decoration.contentRange(in: token.range, source: source) else { continue }
            let range = NSIntersectionRange(contentRange, targetRange)
            guard range.length > 0 else { continue }

            if decoration == .strikethrough {
                textStorage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                continue
            }

            textStorage.enumerateAttribute(.font, in: range, options: .longestEffectiveRangeNotRequired) { value, span, _ in
                let font = value as? NSFont ?? baseFont
                let variant = variants[decoration]?[font] ?? decoratedFont(font, adding: decoration == .bold ? .boldFontMask : .italicFontMask)
                variants[decoration, default: [:]][font] = variant
                textStorage.applyFont(variant, range: span)
            }
        }
    }

    private static func decoratedFont(_ font: NSFont, adding trait: NSFontTraitMask) -> NSFont {
        let manager = NSFontManager.shared
        let current = manager.traits(of: font)
        guard !current.contains(trait) else { return font }
        let requested = current.intersection([.boldFontMask, .italicFontMask]).union(trait)
        let variant = manager.convert(font, toHaveTrait: requested)
        if manager.traits(of: variant).contains(requested) { return variant }

        let fallback = EditorFontResolver.font(for: .fallback, size: font.pointSize)
        return manager.convert(fallback, toHaveTrait: requested)
    }

    private static func headingTextColor(
        for level: Int,
        theme: SyntaxTheme
    ) -> NSColor {
        let strength = Constants.headingColorStrengths[level - 1]
        return theme.headingText.blended(withFraction: strength, of: theme.headingMarker) ?? theme.headingText
    }

}
