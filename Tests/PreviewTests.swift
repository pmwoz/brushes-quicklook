import AppKit
import BrushkitFFI
import XCTest

final class PreviewTests: XCTestCase {
    func testBridgeCopiesOriginalDimensionsSeparatelyFromPixels() throws {
        let set = try loadFixture("root_brush")
        XCTAssertEqual(set.entries.count, 1)
        let entry = try XCTUnwrap(set.entries.first)
        XCTAssertEqual(entry.name, "A")
        XCTAssertEqual(entry.sourceDimensions, BrushSourceDimensions(width: 16, height: 8))
        guard case let .available(width, height, pixels) = entry.tip else {
            return XCTFail("Expected available pixels after the Rust set was freed")
        }
        XCTAssertEqual(width, 8)
        XCTAssertEqual(height, 4)
        XCTAssertEqual(pixels, Data(repeating: 200, count: 32))
    }

    func testUnavailableBridgeEntriesKeepOnlyKnownDimensions() throws {
        let missing = try XCTUnwrap(loadFixture("missing_shape").entries.first)
        XCTAssertNil(missing.sourceDimensions)
        guard case .unavailable = missing.tip else { return XCTFail("Expected a placeholder") }
        let large = try XCTUnwrap(loadFixture("oversized_png").entries.first)
        XCTAssertEqual(large.sourceDimensions, BrushSourceDimensions(width: 60000, height: 60000))
        guard case let .unavailable(reason, _) = large.tip else { return XCTFail("Expected a placeholder") }
        XCTAssertTrue(reason.contains("too large"))
    }

    func testFirstAvailableLimitsEntriesInSetOrder() throws {
        let file = try copyFixture("ordered_set", extension: "brushset")
        defer { try? FileManager.default.removeItem(at: file) }
        let full = try BrushPreviewSet.load(file, budget: .all(cell: 8))
        XCTAssertEqual(full.entries.count, 2)
        let first = try BrushPreviewSet.load(file, budget: LoadBudget(cell: 8, entries: .firstAvailable(1), timeLimit: .seconds(10)))
        XCTAssertEqual(first.entries.map(\.name), [full.entries[0].name])
        guard case .available = first.entries.first?.tip else { return XCTFail("Expected an available tip") }
    }

    func testOnlyAOneBrushFileIsDecodedAgainAtTheSingleBrushSize() throws {
        let budget = LoadBudget.all(cell: 8, singleBrushCell: 12)
        let single = try XCTUnwrap(loadFixture("root_brush", budget: budget).entries.first)
        guard case let .available(width, height, _) = single.tip else { return XCTFail("Expected an available tip") }
        XCTAssertEqual([width, height], [12, 6])

        let file = try copyFixture("ordered_set", extension: "brushset")
        defer { try? FileManager.default.removeItem(at: file) }
        let set = try BrushPreviewSet.load(file, budget: budget)
        XCTAssertEqual(set.entries.count, 2)
        for entry in set.entries {
            guard case let .available(width, height, _) = entry.tip else { return XCTFail("Expected an available tip") }
            XCTAssertEqual(max(width, height), 8)
        }
    }

    func testAOneBrushFormatIsDecodedOnceAtTheSizeASetDecodesItsSingleBrushAgainAt() {
        let oneBrush = BrushFormat.allCases.filter(\.holdsOneBrush)
        XCTAssertEqual(oneBrush, [.brush, .kpp, .myb, .gbr, .gih])
        let setCell = LoadBudget.preview(.abr).entries
        for format in BrushFormat.allCases {
            let budget = LoadBudget.preview(format)
            switch (format.holdsOneBrush, budget.entries) {
            case (true, .all(nil)):
                guard case .all(let singleBrushCell?) = setCell else { return XCTFail("Expected a second decode for a one-brush set") }
                XCTAssertEqual(budget.cell, singleBrushCell, "\(format)")
            case (false, .all(let singleBrushCell?)):
                XCTAssertLessThan(budget.cell, singleBrushCell, "\(format)")
            default:
                XCTFail("\(format) has budget \(budget.entries)")
            }
        }
    }

    @MainActor
    func testKritaPresetWithoutATipShowsItsOwnPictureAndCountsAsPreviewed() throws {
        let file = try copyFixture("no_tip", extension: "kpp")
        defer { try? FileManager.default.removeItem(at: file) }
        let set = try BrushPreviewSet.load(file, budget: .preview(.kpp))
        let entry = try XCTUnwrap(set.entries.first)
        guard case let .unavailable(reason, preset?) = entry.tip else { return XCTFail("Expected the preset's picture, got \(entry.tip)") }
        XCTAssertEqual(reason, "This brush paints without a tip shape.")
        XCTAssertFalse(preset.isMask)
        XCTAssertEqual([preset.width, preset.height], [1, 1])

        let grid = PreviewGrid(fileName: file.lastPathComponent, format: .kpp, set: set)
        let cell = try XCTUnwrap(grid.cells.first)
        XCTAssertNil(cell.image)
        XCTAssertNotNil(cell.presetImage)
        XCTAssertEqual(cell.dimensionsText, "Preset thumbnail")
    }

    @MainActor
    func testKritaPresetWithAnEmptyTipShowsItsOwnPicture() throws {
        let file = try copyFixture("zero_diameter_marker", extension: "kpp")
        defer { try? FileManager.default.removeItem(at: file) }
        let set = try BrushPreviewSet.load(file, budget: .preview(.kpp))
        let entry = try XCTUnwrap(set.entries.first)
        guard case let .unavailable(reason, preset?) = entry.tip else { return XCTFail("Expected the preset's picture, got \(entry.tip)") }
        XCTAssertEqual(reason, "This brush’s tip is empty.")
        XCTAssertFalse(preset.isMask)

        let grid = PreviewGrid(fileName: file.lastPathComponent, format: .kpp, set: set)
        let cell = try XCTUnwrap(grid.cells.first)
        XCTAssertNil(cell.image)
        XCTAssertNotNil(cell.presetImage)
        XCTAssertEqual(cell.dimensionsText, "Preset thumbnail")
    }

    @MainActor
    func testBundleListsItsPresetsWithTipsAndAMyPaintPicture() throws {
        let file = try copyFixture("small_bundle", extension: "bundle")
        defer { try? FileManager.default.removeItem(at: file) }
        let set = try BrushPreviewSet.load(file, budget: .preview(.bundle))
        XCTAssertEqual(set.name, "Seed")
        XCTAssertEqual(set.entries.map(\.name), ["Linked", "Auto", "Pen"])
        let grid = PreviewGrid(fileName: file.lastPathComponent, format: .bundle, set: set)
        XCTAssertEqual(grid.cells.map { $0.image != nil }, [true, true, false])
        XCTAssertEqual(grid.cells.map { $0.presetImage != nil }, [false, false, true])
        XCTAssertEqual(grid.cells.map(\.dimensionsText).last, "Preset thumbnail")
    }

    @MainActor
    func testMyPaintPresetWithoutAPictureIsANoPreviewCellNamedAfterItsFile() throws {
        let file = try copyFixture("pen", extension: "myb")
        defer { try? FileManager.default.removeItem(at: file) }
        let set = try BrushPreviewSet.load(file, budget: .preview(.myb))
        XCTAssertEqual(set.entries.map(\.name), [""])
        let grid = PreviewGrid(fileName: "Ink Pen.myb", format: .myb, set: set)
        let cell = try XCTUnwrap(grid.cells.first)
        XCTAssertEqual(cell.name, "Ink Pen")
        XCTAssertNil(cell.image)
        XCTAssertNil(cell.presetImage)
        XCTAssertEqual(cell.unavailableReason, "This brush paints without a tip shape.")
        XCTAssertEqual(cell.dimensionsText, "Size unknown")
    }

    func testPresetImageDecodesOnlyABoundedPNGAndNeverEnlargesIt() throws {
        XCTAssertNil(PresetImage.make(png: Data("not a png".utf8), maxPixelSize: 64))
        XCTAssertNil(PresetImage.make(png: try png(width: PresetImage.maxSourceSide + 1, height: 1), maxPixelSize: 64))
        let small = try XCTUnwrap(PresetImage.make(png: try png(width: 3, height: 2), maxPixelSize: 1024))
        XCTAssertEqual([small.width, small.height], [3, 2])
        let large = try XCTUnwrap(PresetImage.make(png: try png(width: 64, height: 32), maxPixelSize: 16))
        XCTAssertEqual([large.width, large.height], [16, 8])
    }

    private func png(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    func testLoadWithNoBrushBuiltByTheTimeLimitThrowsTimedOut() throws {
        let file = try copyFixture("ordered_set", extension: "brushset")
        defer { try? FileManager.default.removeItem(at: file) }
        for entries in [LoadBudget.Entries.all(singleBrushCell: nil), .firstAvailable(1)] {
            XCTAssertThrowsError(try BrushPreviewSet.load(file, budget: LoadBudget(cell: 8, entries: entries, timeLimit: .zero))) { error in
                guard case .timedOut = error as? BrushPreviewError else { return XCTFail("Expected timedOut, got \(error)") }
            }
        }
    }

    func testFileAboveTheCeilingIsRefusedWithoutReadingItAlsoThroughASymlink() throws {
        let target = temporaryFile(extension: "abr")
        XCTAssertTrue(FileManager.default.createFile(atPath: target.path, contents: nil))
        let handle = try FileHandle(forWritingTo: target)
        try handle.truncate(atOffset: UInt64(LoadBudget.maxFileSize + 1))
        try handle.close()
        let link = temporaryFile(extension: "abr")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        defer { [link, target].forEach { try? FileManager.default.removeItem(at: $0) } }

        let peak = peakFootprint()
        for url in [target, link] {
            XCTAssertThrowsError(try BrushPreviewSet.load(url, budget: .all(cell: 8))) { error in
                guard case let .tooLarge(size, _) = error as? BrushPreviewError else { return XCTFail("\(url.lastPathComponent): \(error)") }
                XCTAssertEqual(size, LoadBudget.maxFileSize + 1)
            }
        }
        XCTAssertLessThan(peakFootprint() - peak, 64 << 20, "The file above the ceiling was read into memory")
    }

    func testSymlinkToABrushLoadsItsTarget() throws {
        let target = try copyFixture("root_brush")
        let link = temporaryFile(extension: "brush")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        defer { [link, target].forEach { try? FileManager.default.removeItem(at: $0) } }
        XCTAssertEqual(try BrushPreviewSet.load(link, budget: .all(cell: 8)).entries.map(\.name), ["A"])
    }

    func testPartialSourcePairIsUnknown() {
        "Brush".withCString { name in
            let entry = bqk_entry(
                name: name, width: 0, height: 0, pixels: nil, unavailable_reason: nil, source_width: 320, source_height: 0,
                thumbnail: nil, thumbnail_len: 0
            )
            XCTAssertNil(BrushEntry(copying: entry, preset: nil).sourceDimensions)
        }
    }

    func testCoverageBecomesOwnedMaskTintedByFillWithFullInkAt255() throws {
        var source = Data([0, 128, 255])
        let image = try XCTUnwrap(BrushTipImage.make(from: .available(width: 3, height: 1, pixels: source)))

        XCTAssertTrue(image.isMask)
        XCTAssertEqual(image.bitsPerComponent, 8)
        XCTAssertEqual(image.bitsPerPixel, 8)
        XCTAssertEqual(image.bytesPerRow, 3)
        XCTAssertEqual(try XCTUnwrap(image.dataProvider?.data) as Data, Data([0, 128, 255]))

        let black = try draw(image, fill: CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual([black[3], black[7], black[11]], [0, 128, 255])
        XCTAssertEqual(Array(black[8..<11]), [0, 0, 0])
        let white = try draw(image, fill: CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        XCTAssertEqual([white[3], white[7], white[11]], [0, 128, 255])
        XCTAssertEqual(Array(white[8..<11]), [255, 255, 255])
        XCTAssertEqual(Array(white[4..<7]), [128, 128, 128], "Premultiplied white at half coverage")

        source[0] = 255
        source = Data()
        XCTAssertEqual(source.count, 0)
        let redrawn = try draw(image, fill: CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual([redrawn[3], redrawn[7], redrawn[11]], [0, 128, 255])
        let scoped = try XCTUnwrap(BrushTipImage.make(from: .available(width: 1, height: 1, pixels: Data([255]))))
        XCTAssertEqual(try draw(scoped, fill: CGColor(red: 0, green: 0, blue: 0, alpha: 1)), [0, 0, 0, 255])
    }

    private func draw(_ image: CGImage, fill: CGColor) throws -> [UInt8] {
        let width = image.width
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(fill)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: 1))
        let bytes = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: width * 4)
        return Array(UnsafeBufferPointer(start: bytes, count: width * 4))
    }

    @MainActor
    func testSupersededRequestCompletesOnceAndCannotReplaceNewPreview() {
        let controller = PreviewViewController()
        var oldCompletions: [Error?] = []
        var newCompletions: [Error?] = []
        let old = controller.beginPreview { oldCompletions.append($0) }
        let current = controller.beginPreview { newCompletions.append($0) }
        XCTAssertEqual(oldCompletions.count, 1)
        XCTAssertEqual((oldCompletions[0] as NSError?)?.code, NSUserCancelledError)
        XCTAssertNil(controller.preview)
        let set = BrushPreviewSet(name: "Current set", entries: [
            BrushEntry(name: "Same name", tip: .available(width: 1, height: 1, pixels: Data([255])), sourceDimensions: nil),
            BrushEntry(name: "Same name", tip: .unavailable(reason: "no Shape.png"), sourceDimensions: nil),
        ], notReached: 0)
        controller.finishPreview(current, result: .success(PreviewGrid(fileName: "current.brushset", format: .brushset, set: set)))
        controller.finishPreview(old, result: .success(PreviewGrid(fileName: "old.brush", format: .brush, set: BrushPreviewSet(name: "Stale", entries: [], notReached: 0))))
        controller.finishPreview(current, result: .failure(BrushPreviewError.damaged("Late")))
        XCTAssertEqual(newCompletions.count, 1)
        XCTAssertNil(newCompletions[0])
        XCTAssertEqual(oldCompletions.count, 1)
        XCTAssertTrue(controller.view.subviews.contains { $0 === controller.preview })
        let grid = controller.preview?.rootView.grid
        XCTAssertEqual(grid?.setName, "Current set")
        XCTAssertEqual(grid?.cells.count, 2)
        XCTAssertNotNil(grid?.cells[0].image)
        XCTAssertNil(grid?.cells[1].image)
        _ = controller.beginPreview { _ in }
        XCTAssertNil(controller.preview, "Changing files clears the previous content")
    }

    @MainActor
    func testPreparePreviewLoadsAndInstallsHostedGrid() async throws {
        let file = try copyFixture("root_brush")
        defer { try? FileManager.default.removeItem(at: file) }
        let controller = PreviewViewController()
        let completed = expectation(description: "Quick Look preparation completed")
        var completions: [Error?] = []
        controller.preparePreviewOfFile(at: file) { error in
            completions.append(error)
            completed.fulfill()
        }
        let result = await XCTWaiter.fulfillment(of: [completed], timeout: 5)
        XCTAssertEqual(result, .completed)
        XCTAssertEqual(completions.count, 1)
        XCTAssertNil(completions.first ?? nil)
        let hosted = try XCTUnwrap(controller.preview)
        XCTAssertTrue(controller.view.subviews.contains { $0 === hosted })
        let grid = try XCTUnwrap(hosted.rootView.grid)
        XCTAssertEqual(grid.fileName, file.lastPathComponent)
        XCTAssertEqual(grid.format, .brush)
        XCTAssertEqual(grid.cells.count, 1)
        let cell = try XCTUnwrap(grid.cells.first)
        XCTAssertEqual(cell.name, "A")
        XCTAssertEqual(cell.sourceDimensions, BrushSourceDimensions(width: 16, height: 8))
        XCTAssertNotNil(cell.image)
    }

    @MainActor
    func testFailureInstallsErrorViewAndCompletesOnceWithoutError() throws {
        let controller = PreviewViewController()
        var completions: [Error?] = []
        let id = controller.beginPreview { completions.append($0) }
        controller.finishPreview(id, result: .failure(BrushPreviewError.damaged("block claims 9 bytes")))
        controller.finishPreview(id, result: .success(PreviewGrid(fileName: "bad.abr", format: .abr, set: BrushPreviewSet(name: nil, entries: [], notReached: 0))))
        XCTAssertEqual(completions.count, 1)
        XCTAssertNil(completions[0])
        let hosted = try XCTUnwrap(controller.preview)
        XCTAssertTrue(controller.view.subviews.contains { $0 === hosted })
        let failure = try XCTUnwrap(hosted.rootView.failure)
        XCTAssertEqual(failure.message, "The file looks damaged or incomplete.")
        XCTAssertEqual(failure.details, "block claims 9 bytes")
    }

    @MainActor
    func testOnlyDamagedFilesHideTheParserMessageUnderDetails() {
        let damaged = PreviewFailure(error: BrushPreviewError.damaged("malformed block at offset 4"))
        XCTAssertEqual(damaged.message, "The file looks damaged or incomplete.")
        XCTAssertEqual(damaged.details, "malformed block at offset 4")

        let tooLarge = PreviewFailure(error: BrushPreviewError.tooLarge(size: 600 << 20, limit: 512 << 20))
        XCTAssertEqual(tooLarge.message, "This file is 600 MB. Files above 512 MB are not previewed.")
        XCTAssertNil(tooLarge.details)
        let timedOut = PreviewFailure(error: BrushPreviewError.timedOut(.seconds(10)))
        XCTAssertEqual(timedOut.message, "Previewing took longer than 10 seconds.")
        XCTAssertNil(timedOut.details)

        let denied = CocoaError(.fileReadNoPermission)
        let unreadable = PreviewFailure(error: denied)
        XCTAssertEqual(unreadable.message, denied.localizedDescription)
        XCTAssertNil(unreadable.details)
    }

    func testGridCountsBrushesTheParserDidNotReach() {
        let set = BrushPreviewSet(name: nil, entries: [
            BrushEntry(name: "Built", tip: .available(width: 1, height: 1, pixels: Data([255])), sourceDimensions: nil),
        ], notReached: 3)
        let grid = PreviewGrid(fileName: "big.brushset", format: .brushset, set: set)
        XCTAssertEqual(grid.notReached, 3)
        XCTAssertEqual(PreviewGrid.notReachedText(3), "3 more brushes were not loaded. Previews stop loading after 10 seconds.")
        XCTAssertEqual(PreviewGrid.notReachedText(1), "1 more brush was not loaded. Previews stop loading after 10 seconds.")
    }

    func testHeaderTitleIsTheSetsOwnNameOrTheBrushCount() {
        func header(_ setName: String?, brushes: Int, unavailable: Int) -> [String?] {
            let header = PreviewGrid.header(fileName: "Inks.abr", setName: setName, brushes: brushes, unavailable: unavailable)
            return [header.title, header.subtitle]
        }
        XCTAssertEqual(header(nil, brushes: 1, unavailable: 0), ["1 brush", nil])
        XCTAssertEqual(header(nil, brushes: 26, unavailable: 3), ["26 brushes", "3 without preview"])
        XCTAssertEqual(header(nil, brushes: 16, unavailable: 16), ["16 brushes", "all without preview"])
        XCTAssertEqual(header("Inks", brushes: 2, unavailable: 0), ["2 brushes", nil], "A set named after its file has no name of its own")
        XCTAssertEqual(header("Washes", brushes: 12, unavailable: 0), ["Washes", "12 brushes"])
        XCTAssertEqual(header("Washes", brushes: 12, unavailable: 1), ["Washes", "12 brushes · 1 without preview"])
    }

    func testAReasonNeverWrapsWithOneWordOnItsLastLine() {
        XCTAssertEqual("The file has no image.".keepingLastTwoWordsTogether, "The file has no\u{00A0}image.")
        XCTAssertEqual("Unreadable".keepingLastTwoWordsTogether, "Unreadable")
    }

    private func temporaryFile(extension fileExtension: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
    }

    private func copyFixture(_ name: String, extension fileExtension: String = "brush") throws -> URL {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil))
        let file = temporaryFile(extension: fileExtension)
        try FileManager.default.copyItem(at: source, to: file)
        return file
    }

    private func peakFootprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        XCTAssertEqual(result, KERN_SUCCESS)
        return Int(info.ledger_phys_footprint_peak)
    }

    private func loadFixture(_ name: String, budget: LoadBudget = .all(cell: 8)) throws -> BrushPreviewSet {
        let file = try copyFixture(name)
        defer { try? FileManager.default.removeItem(at: file) }
        return try BrushPreviewSet.load(file, budget: budget)
    }
}

private extension LoadBudget {
    static func all(cell: Int, singleBrushCell: Int? = nil) -> LoadBudget {
        LoadBudget(cell: cell, entries: .all(singleBrushCell: singleBrushCell), timeLimit: .seconds(10))
    }
}

private extension PreviewContent {
    var grid: PreviewGrid? {
        if case .grid(let grid) = self { grid } else { nil }
    }

    var failure: PreviewFailure? {
        if case .failure(let failure) = self { failure } else { nil }
    }
}
