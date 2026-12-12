import AppKit
import XCTest

final class ThumbnailTests: XCTestCase {
    private let size = CGSize(width: 128, height: 128)
    private let unavailable = BrushTip.unavailable(reason: "No shape")

    func testNoUsableTipsShowsNoTipsState() {
        for tips: [BrushTip] in [[], [unavailable], [unavailable, .available(width: 2, height: 2, pixels: Data([255]))]] {
            let thumbnail = BrushThumbnail(format: .abr, tips: tips, size: size)
            guard case .empty(.noTips) = thumbnail.layout else { return XCTFail("Expected the no-tips state") }
        }
    }

    func testOneToThreeUsableTipsShowsFirstTip() throws {
        for count in 1...3 {
            let tips = [unavailable] + (1...count).map { tip(UInt8($0)) }
            let thumbnail = BrushThumbnail(format: .brush, tips: tips, size: size)
            guard case let .single(image) = thumbnail.layout else { return XCTFail("Expected a single tip for \(count) tips") }
            XCTAssertEqual(try pixels(image), Data([1]))
        }
    }

    func testFourTipsBelow64PointsShowsFirstTip() throws {
        let thumbnail = BrushThumbnail(format: .abr, tips: (1...4).map { tip(UInt8($0)) }, size: CGSize(width: 63, height: 63))
        guard case let .single(image) = thumbnail.layout else { return XCTFail("Expected a single tip for a small icon") }
        XCTAssertEqual(try pixels(image), Data([1]))
    }

    func testTipCountIsOneBelow64PointsOnTheShorterSide() {
        XCTAssertEqual(BrushThumbnail.tipCount(for: CGSize(width: 16, height: 16)), 1)
        XCTAssertEqual(BrushThumbnail.tipCount(for: CGSize(width: 63, height: 63)), 1)
        XCTAssertEqual(BrushThumbnail.tipCount(for: CGSize(width: 128, height: 32)), 1)
        XCTAssertEqual(BrushThumbnail.tipCount(for: CGSize(width: 64, height: 64)), 4)
    }

    func testTipsAreDecodedAtTheRequestedPixelSizeUpTo1024() {
        for (points, expected) in [(512, 1024), (128, 256), (16, 32), (1024, 1024)] {
            let size = CGSize(width: points, height: points)
            XCTAssertEqual(LoadBudget.thumbnail(.abr, maximumSize: size, scale: 2, tips: 4).cell, expected, "\(points) pt at 2x")
        }
    }

    func testOnlyASetDecodesJustItsFirstAvailableTips() {
        for format in BrushFormat.allCases {
            let entries = LoadBudget.thumbnail(format, maximumSize: size, scale: 2, tips: 4).entries
            switch (format.holdsOneBrush, entries) {
            case (true, .all(nil)), (false, .firstAvailable(4)): break
            default: XCTFail("\(format) has budget \(entries)")
            }
        }
    }

    func testAFileWithoutADrawableTipShowsTheFirstPresetPicture() throws {
        let first = try picture(red: 255), second = try picture(red: 128)
        let presets: [BrushTip] = [unavailable, .unavailable(reason: "No tip shape", preset: first), .unavailable(reason: "No tip shape", preset: second)]
        guard case let .preset(image) = BrushThumbnail(format: .bundle, tips: presets, size: size).layout else {
            return XCTFail("Expected the preset's picture")
        }
        XCTAssertTrue(image === first)
        guard case .single = BrushThumbnail(format: .bundle, tips: presets + [tip(1)], size: size).layout else {
            return XCTFail("A drawable tip comes before a preset's picture")
        }
    }

    func testLoadKritaPresetWithoutATipShowsItsPictureAndMyPaintPresetAGlyph() throws {
        let kpp = try copyFixture("no_tip", extension: "kpp")
        let myb = try copyFixture("pen", extension: "myb")
        defer { [kpp, myb].forEach { try? FileManager.default.removeItem(at: $0) } }
        guard case .preset = try BrushThumbnail.load(kpp, maximumSize: size, scale: 2).layout else {
            return XCTFail("Expected the preset's picture")
        }
        guard case .empty(.noTips) = try BrushThumbnail.load(myb, maximumSize: size, scale: 2).layout else {
            return XCTFail("A .myb read on its own has no picture")
        }
    }

    func testLoadKritaPresetWithAnEmptyTipShowsItsPicture() throws {
        let kpp = try copyFixture("zero_diameter_marker", extension: "kpp")
        defer { try? FileManager.default.removeItem(at: kpp) }
        guard case .preset = try BrushThumbnail.load(kpp, maximumSize: size, scale: 2).layout else {
            return XCTFail("Expected the preset's picture")
        }
    }

    func testPresetPictureDrawsInItsOwnColoursOnTheCard() throws {
        let thumbnail = BrushThumbnail(format: .kpp, tips: [.unavailable(reason: "No tip shape", preset: try picture(red: 255))], size: size)
        let context = try draw(thumbnail, pixels: 128)
        XCTAssertEqual(try pixel(context, x: 64, y: 75), [255, 0, 0, 255])
    }

    func testGridUsesFirstFourUsableTipsInOrderAt64Points() throws {
        let tips = [unavailable, tip(1), tip(2), unavailable,
                    .available(width: 0, height: 1, pixels: Data()), tip(3), tip(4), tip(5)]
        let thumbnail = BrushThumbnail(format: .brushset, tips: tips, size: CGSize(width: 64, height: 64))
        guard case let .grid(images) = thumbnail.layout else { return XCTFail("Expected a grid at 64 points") }
        XCTAssertEqual(try images.map(pixels), [Data([1]), Data([2]), Data([3]), Data([4])])
        let narrow = BrushThumbnail(format: .brushset, tips: tips, size: CGSize(width: 128, height: 32))
        guard case .single = narrow.layout else { return XCTFail("The drawn square follows the shorter side") }
    }

    func testLoadRootBrushShowsSingleTip() throws {
        let file = try copyFixture("root_brush", extension: "brush")
        defer { try? FileManager.default.removeItem(at: file) }

        let thumbnail = try BrushThumbnail.load(file, maximumSize: CGSize(width: 3.25, height: 2), scale: 2)
        XCTAssertEqual(thumbnail.format, .brush)
        guard case let .single(image) = thumbnail.layout else { return XCTFail("Expected the fixture's tip") }
        XCTAssertEqual(image.width, 7, "Decode size uses the longer side in pixels")
        XCTAssertEqual(image.height, 4)
    }

    func testZeroAreaTipDoesNotTakeTheSingleTipSlot() throws {
        let file = try copyFixture("zero_area_tip", extension: "abr")
        defer { try? FileManager.default.removeItem(at: file) }

        let thumbnail = try BrushThumbnail.load(file, maximumSize: CGSize(width: 32, height: 32), scale: 1)
        guard case let .single(image) = thumbnail.layout else { return XCTFail("Expected the drawable tip after the zero-area one") }
        XCTAssertEqual(image.width, 1)
        XCTAssertEqual(image.height, 1)
    }

    func testParsedFileWithoutDrawableTipShowsNoTipsState() throws {
        let file = try copyFixture("missing_shape", extension: "brush")
        defer { try? FileManager.default.removeItem(at: file) }

        let thumbnail = try BrushThumbnail.load(file, maximumSize: size, scale: 2)
        guard case .empty(.noTips) = thumbnail.layout else { return XCTFail("Expected the no-tips state") }
    }

    func testCorruptAndMissingFilesShowUnreadableState() throws {
        let file = temporaryFile(extension: "abr")
        try Data("Not a brush file".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        for url in [file, temporaryFile(extension: "abr")] {
            let thumbnail = try BrushThumbnail.load(url, maximumSize: size, scale: 2)
            XCTAssertEqual(thumbnail.format, .abr)
            guard case .empty(.unreadable) = thumbnail.layout else { return XCTFail("Expected the unreadable state after a load error") }
        }
    }

    func testFileAboveTheSizeLimitShowsNotLoadedState() throws {
        let file = temporaryFile(extension: "abr")
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: nil))
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(LoadBudget.maxFileSize + 1))
        try handle.close()

        let thumbnail = try BrushThumbnail.load(file, maximumSize: size, scale: 2)
        guard case .empty(.notLoaded) = thumbnail.layout else { return XCTFail("Expected the not-loaded state, got \(thumbnail.layout)") }
        let unreadable = try BrushThumbnail.load(temporaryFile(extension: "abr"), maximumSize: size, scale: 2)
        let drawn = try bitmap(draw(thumbnail, pixels: 128))
        XCTAssertEqual(drawn, try bitmap(draw(BrushThumbnail(format: .abr, tips: [], size: size), pixels: 128)),
                       "Draws the brush glyph and badge of the no-tips state")
        XCTAssertNotEqual(drawn, try bitmap(draw(unreadable, pixels: 128)), "Does not draw the warning glyph")
    }

    func testOnlyTooLargeAndTimedOutLoadErrorsShowNotLoadedState() {
        let cases: [(any Error, BrushThumbnail.EmptyReason)] = [
            (BrushPreviewError.timedOut(.seconds(5)), .notLoaded),
            (BrushPreviewError.tooLarge(size: 600 << 20, limit: 512 << 20), .notLoaded),
            (BrushPreviewError.damaged("malformed block"), .unreadable),
            (CocoaError(.fileReadNoSuchFile), .unreadable),
        ]
        for (error, expected) in cases {
            XCTAssertEqual(BrushThumbnail.EmptyReason(loadError: error), expected, "\(error)")
        }
    }

    func testPillIsFilledWithTheFormatColourAt128Points() throws {
        for (format, expected) in [(BrushFormat.abr, [47, 111, 237, 255]), (.brushset, [199, 77, 20, 255]), (.bundle, [117, 61, 184, 255])] {
            let context = try draw(BrushThumbnail(format: format, tips: [], size: size), pixels: 128)
            for (actual, expected) in zip(try pixel(context, x: 64, y: 15), expected) {
                XCTAssertEqual(Int(actual), expected, accuracy: 1, "\(format)")
            }
        }
    }

    func testPillIs13PointsTallAt64PointsSoItsTextStaysReadable() throws {
        let context = try draw(BrushThumbnail(format: .abr, tips: [], size: CGSize(width: 64, height: 64)), pixels: 128)
        let pixelsPerPoint = 2.0
        let pillBottom = 128 * 0.10
        let pillTop = pillBottom + 13 * pixelsPerPoint
        for (actual, expected) in zip(try pixel(context, x: 64, y: Int(pillTop) - 2), [47, 111, 237, 255]) {
            XCTAssertEqual(Int(actual), expected, accuracy: 1)
        }
        XCTAssertEqual(try pixel(context, x: 64, y: Int(pillTop) + 3), [255, 255, 255, 255])
    }

    func testLongestBadgeKeeps4PointsFromTheCardSidesAt64Points() throws {
        let context = try draw(BrushThumbnail(format: .brushset, tips: [], size: CGSize(width: 64, height: 64)), pixels: 128)
        let pixelsPerPoint = 2.0
        let cardLeft = 128 * 0.06
        let cardRight = 128 - cardLeft
        let margin = 4 * pixelsPerPoint
        let pillMiddle = Int(128 * 0.10 + 13 * pixelsPerPoint / 2)
        for x in [Int(cardLeft) + 3, Int(cardLeft + margin) - 1, Int(cardRight - margin) + 1, Int(cardRight) - 3] {
            XCTAssertEqual(try pixel(context, x: x, y: pillMiddle), [255, 255, 255, 255], "x \(x) is beside the pill")
        }
        for (actual, expected) in zip(try pixel(context, x: 64, y: Int(128 * 0.10) + 3), [199, 77, 20, 255]) {
            XCTAssertEqual(Int(actual), expected, accuracy: 1)
        }
    }

    func testWhiteBadgeTextReaches4Point5To1ContrastOnEveryFormatColour() throws {
        func luminance(_ color: CGColor) throws -> Double {
            let linear = try XCTUnwrap(color.components).prefix(3).map { component -> Double in
                let value = Double(component)
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        for format in BrushFormat.allCases {
            XCTAssertGreaterThanOrEqual(1.05 / (try luminance(format.style.color) + 0.05), 4.5, "\(format)")
        }
    }

    func testBelow64PointsAStripReplacesThePill() throws {
        let context = try draw(BrushThumbnail(format: .abr, tips: [], size: CGSize(width: 32, height: 32)), pixels: 64)
        for (actual, expected) in zip(try pixel(context, x: 32, y: 5), [47, 111, 237, 255]) {
            XCTAssertEqual(Int(actual), expected, accuracy: 1)
        }
        XCTAssertEqual(try pixel(context, x: 32, y: 12), [255, 255, 255, 255], "No pill above the strip")
    }

    func testEmptyStatesDrawAGlyphOnTheCard() throws {
        let noTips = BrushThumbnail(format: .abr, tips: [], size: size)
        let unreadable = try BrushThumbnail.load(temporaryFile(extension: "abr"), maximumSize: size, scale: 1)
        for thumbnail in [noTips, unreadable] {
            let context = try draw(thumbnail, pixels: 128)
            // The glyph is centred 42% down the card, around (64, 73) in drawing space.
            let region = try (61..<85).flatMap { y in try (52..<76).map { x in Int(try pixel(context, x: x, y: y)[0]) } }
            XCTAssertLessThan(region.reduce(0, +) / region.count, 245, "\(thumbnail.layout) draws a glyph")
        }
    }

    func testFullInkTipDrawsNearBlackAtCardCentre() throws {
        let context = try draw(BrushThumbnail(format: .brush, tips: [tip(255, side: 64)], size: size), pixels: 128)
        let centre = try pixel(context, x: 64, y: 64)
        for channel in centre.prefix(3) {
            // Generic gray 0.1 converts to approximately 34 in the sRGB bitmap.
            XCTAssertEqual(Int(channel), 34, accuracy: 2)
        }
        XCTAssertEqual(centre[3], 255)
    }

    func testSmallTipIsNotEnlargedPastTwoPointsPerSourcePixel() throws {
        let sourceSide = 4
        let context = try draw(BrushThumbnail(format: .brush, tips: [tip(255, side: sourceSide)], size: size), pixels: 128)
        let tipAreaCentre = (x: 64, y: 75)
        let beyondDrawnTip = sourceSide * 2 / 2 + 8
        XCTAssertEqual(Int(try pixel(context, x: tipAreaCentre.x, y: tipAreaCentre.y)[0]), 34, accuracy: 2)
        for (dx, dy) in [(0, -beyondDrawnTip), (-beyondDrawnTip, 0), (beyondDrawnTip, 0), (0, beyondDrawnTip)] {
            let (x, y) = (tipAreaCentre.x + dx, tipAreaCentre.y + dy)
            XCTAssertEqual(try pixel(context, x: x, y: y), [255, 255, 255, 255], "(\(x), \(y)) is outside the tip")
        }
    }

    func testGridDrawsInRowsFromTheTop() throws {
        let thumbnail = BrushThumbnail(format: .abr, tips: [255, 170, 85, 0].map { tip($0, side: 32) }, size: size)
        let context = try draw(thumbnail, pixels: 128)
        let centres = [(x: 39, y: 97), (x: 89, y: 97), (x: 39, y: 54), (x: 89, y: 54)]
        let shades = try centres.map { try pixel(context, x: $0.x, y: $0.y)[0] }
        XCTAssertLessThan(shades[0], shades[1])
        XCTAssertLessThan(shades[1], shades[2])
        XCTAssertLessThan(shades[2], shades[3])
        XCTAssertEqual(shades[3], 255)
    }

    private func tip(_ coverage: UInt8, side: Int = 1) -> BrushTip {
        .available(width: side, height: side, pixels: Data(repeating: coverage, count: side * side))
    }

    /// A 4×4 opaque sRGB picture, as a Krita preset's thumbnail decodes.
    private func picture(red: UInt8) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: CGFloat(red) / 255, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return try XCTUnwrap(context.makeImage())
    }

    private func pixels(_ image: CGImage) throws -> Data {
        try XCTUnwrap(image.dataProvider?.data) as Data
    }

    private func temporaryFile(extension fileExtension: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
    }

    private func copyFixture(_ name: String, extension fileExtension: String) throws -> URL {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil))
        let file = temporaryFile(extension: fileExtension)
        try FileManager.default.copyItem(at: source, to: file)
        return file
    }

    private func draw(_ thumbnail: BrushThumbnail, pixels side: Int) throws -> CGContext {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        thumbnail.draw(in: context, pixelSize: CGSize(width: side, height: side))
        return context
    }

    private func bitmap(_ context: CGContext) throws -> Data {
        Data(bytes: try XCTUnwrap(context.data), count: context.bytesPerRow * context.height)
    }

    private func pixel(_ context: CGContext, x: Int, y: Int) throws -> [UInt8] {
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // Bitmap rows start at the top, while the drawing space starts at the bottom.
        let offset = (context.height - 1 - y) * context.bytesPerRow + x * 4
        return Array(UnsafeBufferPointer(start: data + offset, count: 4))
    }
}
