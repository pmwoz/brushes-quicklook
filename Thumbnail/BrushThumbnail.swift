import AppKit
import os

private let logger = Logger(subsystem: "pl.esdesign.brushesquicklook", category: "thumbnail")

struct BrushThumbnail {
    enum Layout {
        case empty(EmptyReason)
        case single(CGImage)
        case grid([CGImage])
        /// A Krita preset's own picture, for a file with no drawable tip.
        case preset(CGImage)
    }

    enum EmptyReason {
        case noTips, notLoaded, unreadable

        /// A file that is too large or too slow to load may still be a valid brush file.
        init(loadError: any Error) {
            switch loadError as? BrushPreviewError {
            case .tooLarge, .timedOut: self = .notLoaded
            case .damaged, .unsupportedExtension, nil: self = .unreadable
            }
        }
    }

    enum Badge {
        case pill, strip
    }

    static let maxTips = 4
    static let minimumPillHeight: CGFloat = 13
    static let badgeSideMargin: CGFloat = 4

    private static func isLarge(_ size: CGSize) -> Bool {
        min(size.width, size.height) >= 64
    }

    static func tipCount(for size: CGSize) -> Int {
        isLarge(size) ? maxTips : 1
    }

    let format: BrushFormat
    let badge: Badge
    let layout: Layout
    let pointSide: CGFloat

    init(format: BrushFormat, tips: [BrushTip], size: CGSize) {
        let images = Array(tips.lazy.compactMap { BrushTipImage.make(from: $0) }.prefix(Self.tipCount(for: size)))
        let preset = tips.lazy.compactMap { tip -> CGImage? in
            if case .unavailable(_, let preset?) = tip { preset } else { nil }
        }.first
        let layout: Layout = if images.count == Self.maxTips {
            .grid(images)
        } else if let first = images.first {
            .single(first)
        } else if let preset {
            .preset(preset)
        } else {
            .empty(.noTips)
        }
        self.init(format: format, layout: layout, size: size)
    }

    private init(format: BrushFormat, layout: Layout, size: CGSize) {
        self.format = format
        pointSide = min(size.width, size.height)
        badge = Self.isLarge(size) ? .pill : .strip
        self.layout = layout
    }

    /// Throws only for an extension that is not a brush format. Load errors become an empty state.
    static func load(_ url: URL, maximumSize: CGSize, scale: CGFloat) throws -> BrushThumbnail {
        let format = try BrushFormat(url: url)
        let budget = LoadBudget.thumbnail(format, maximumSize: maximumSize, scale: scale, tips: tipCount(for: maximumSize))
        let set: BrushPreviewSet
        do {
            set = try BrushPreviewSet.load(url, budget: budget)
        } catch {
            let reason = EmptyReason(loadError: error)
            // A file system error names the user's file, so only its domain and code are logged.
            let detail = (error as? BrushPreviewError)?.localizedDescription
                ?? "\((error as NSError).domain) \((error as NSError).code)"
            logger.notice("Glyph \(String(describing: reason), privacy: .public): \(detail, privacy: .public)")
            return BrushThumbnail(format: format, layout: .empty(reason), size: maximumSize)
        }
        let thumbnail = BrushThumbnail(format: format, tips: set.entries.map(\.tip), size: maximumSize)
        if case .empty = thumbnail.layout {
            logger.notice("Glyph noTips: none of the \(set.entries.count) entries had a drawable tip")
        }
        return thumbnail
    }

    func draw(in context: CGContext, pixelSize: CGSize) {
        context.saveGState()
        defer { context.restoreGState() }
        let side = min(pixelSize.width, pixelSize.height)
        let pixelsPerPoint = side / pointSide
        let card = CGRect(origin: .zero, size: pixelSize).insetBy(dx: side * 0.06, dy: side * 0.06)
        let cardShape = CGPath(roundedRect: card, cornerWidth: side * 0.06, cornerHeight: side * 0.06, transform: nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.setShadow(offset: CGSize(width: 0, height: -side * 0.01), blur: side * 0.02,
                          color: CGColor(gray: 0, alpha: 0.35))
        context.addPath(cardShape)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)

        let pillHeight = max(side * 0.14, Self.minimumPillHeight * pixelsPerPoint)
        let stripHeight = max(2, side * 0.09)
        let reserved = switch badge {
        case .pill: pillHeight + side * 0.04
        case .strip: stripHeight
        }
        let content = CGRect(
            x: card.minX, y: card.minY + reserved,
            width: card.width, height: card.height - reserved
        ).insetBy(dx: side * 0.06, dy: side * 0.04)
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        context.interpolationQuality = .high

        func fitted(_ image: CGImage, in rect: CGRect) -> CGRect {
            let scale = min(
                rect.width / CGFloat(image.width), rect.height / CGFloat(image.height),
                BrushTipImage.maxPointsPerSourcePixel * pixelsPerPoint
            )
            let width = CGFloat(image.width) * scale
            let height = CGFloat(image.height) * scale
            return CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        }

        func fit(_ image: CGImage, in rect: CGRect) {
            context.draw(image, in: fitted(image, in: rect))
        }

        switch layout {
        case let .empty(reason):
            let symbol = switch reason {
            case .noTips, .notLoaded: "paintbrush.pointed"
            case .unreadable: "exclamationmark.triangle"
            }
            let glyph = side * 0.38
            drawSymbol(symbol, in: CGRect(
                x: card.midX - glyph / 2, y: card.maxY - card.height * 0.42 - glyph / 2,
                width: glyph, height: glyph
            ), context: context)
        case let .single(image):
            fit(image, in: content)
        case let .preset(image):
            let frame = fitted(image, in: content)
            context.saveGState()
            context.addPath(CGPath(roundedRect: frame, cornerWidth: side * 0.03, cornerHeight: side * 0.03, transform: nil))
            context.clip()
            context.draw(image, in: frame)
            context.restoreGState()
        case let .grid(images):
            let gap = side * 0.03
            let width = (content.width - gap) / 2
            let height = (content.height - gap) / 2
            for (index, image) in images.enumerated() {
                let column = CGFloat(index % 2)
                let row = CGFloat(index / 2)
                fit(image, in: CGRect(
                    x: content.minX + column * (width + gap),
                    y: content.maxY - (row + 1) * height - row * gap,
                    width: width, height: height
                ))
            }
        }

        let style = format.style
        context.setFillColor(style.color)
        switch badge {
        case .pill:
            func measured(_ width: NSFont.Width) -> (line: CTLine, bounds: CGRect) {
                let font = NSFont.systemFont(ofSize: pillHeight * 0.55, weight: .bold, width: width)
                let text = NSAttributedString(string: style.badge, attributes: [.font: font, .foregroundColor: NSColor.white])
                let line = CTLineCreateWithAttributedString(text)
                return (line, CTLineGetImageBounds(line, context))
            }
            var (line, bounds) = measured(.standard)
            if bounds.width + pillHeight > card.width - 2 * Self.badgeSideMargin * pixelsPerPoint {
                (line, bounds) = measured(.condensed)
            }
            let pill = CGRect(
                x: card.midX - (bounds.width + pillHeight) / 2, y: card.minY + side * 0.04,
                width: bounds.width + pillHeight, height: pillHeight
            )
            context.addPath(CGPath(roundedRect: pill, cornerWidth: pillHeight / 2, cornerHeight: pillHeight / 2, transform: nil))
            context.fillPath()
            context.textMatrix = .identity
            context.textPosition = CGPoint(
                x: pill.midX - bounds.width / 2 - bounds.minX,
                y: pill.midY - bounds.height / 2 - bounds.minY
            )
            CTLineDraw(line, context)
        case .strip:
            context.addPath(cardShape)
            context.clip()
            context.fill(CGRect(x: card.minX, y: card.minY, width: card.width, height: stripHeight))
        }
    }

    /// Draws through a context wrapped for this call only, because Quick Look calls the
    /// drawing block off the main thread with no current NSGraphicsContext.
    private func drawSymbol(_ name: String, in rect: CGRect, context: CGContext) {
        let configuration = NSImage.SymbolConfiguration(pointSize: rect.height, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.black]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let scale = min(rect.width / image.size.width, rect.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(
            in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: 0.45
        )
    }
}
