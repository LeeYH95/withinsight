import AppKit
import SwiftUI
import XCTest
@testable import Tendedero

final class RopeGroupingTests: XCTestCase {
    @MainActor func testImagesOutgrowViewportAndKeepTheirOrderAfterRestart() async throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line
        fixture.defaults.set(25, forKey: "keepOnLine")
        line.visibleCount = 7
        line.revealed = true

        for _ in 0..<8 { try fixture.hangImage() }
        let firstEight = line.items.map(\.url)
        XCTAssertEqual(line.ropePresentation.groups.first?.members.count, 8)
        line.toggleRopeGroup(.images)
        for _ in 8..<27 { try fixture.hangImage() }
        let expected = (0..<27).map { fixture.directory.appendingPathComponent("sample-\($0).png") }
        XCTAssertEqual(firstEight, Array(expected.prefix(8)))
        XCTAssertEqual(line.ropePresentation.groups.first?.members.map(\.url), Array(expected.reversed()))
        XCTAssertEqual(line.expandedRopeGroup, .images)

        line.visibleCount = 3
        line.scroll(by: 10_000)
        XCTAssertEqual(line.scroll, 24 * Layout.spacing)
        let first = try XCTUnwrap(line.ropePresentation.groups.first?.cover.id)
        XCTAssertGreaterThan(line.hangingX(for: first, width: 1024), 0)
        XCTAssertEqual(fixture.defaults.stringArray(forKey: "pegged"), expected.map(\.path))

        let reopened = Line(restoring: false, gusts: false, defaults: fixture.defaults)
        reopened.visibleCount = 3
        await reopened.restorePhotos()
        reopened.restoreOrdering()
        XCTAssertEqual(reopened.items.map(\.url), expected)
        XCTAssertEqual(reopened.ropePresentation.groups.first?.members.map(\.url), Array(expected.reversed()))
        XCTAssertEqual(reopened.ropePresentation.groups.first?.cover.url, expected.last)
    }

    @MainActor func testNewestImageIsTheCoverAndVisibleOnOpenAndArrival() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line
        line.visibleCount = 7
        for _ in 0..<7 { fixture.hangNote() }
        for _ in 0..<39 { try fixture.hangImage() }
        let images = line.items.suffix(39).map(\.id)
        let newest = try XCTUnwrap(images.last)
        let oldest = try XCTUnwrap(images.first)
        let group = try XCTUnwrap(line.ropePresentation.groups.first { $0.kind == .images })
        XCTAssertEqual(group.cover.id, newest)
        XCTAssertEqual(group.members.count, 39)
        XCTAssertEqual(line.ropePresentation.slotIDs, [RopeGroupKind.notes.id, group.id])

        line.toggleRopeGroup(.images)
        XCTAssertEqual(line.ropePresentation.slotIDs, [RopeGroupKind.notes.id] + images.reversed())
        let start = line.hangingX(for: newest, width: 1920)
        let leftmost = (1920 - Layout.controlsWidth - CGFloat(line.visibleCount - 1) * Layout.spacing) / 2
        XCTAssertEqual(start, leftmost, accuracy: 0.5)
        line.scroll(by: -100_000)
        XCTAssertGreaterThan(line.hangingX(for: oldest, width: 1920), 0)
        XCTAssertLessThan(line.hangingX(for: oldest, width: 1920), 1920 - Layout.controlsWidth)

        try fixture.hangImage()
        let arrival = try XCTUnwrap(line.items.last?.id)
        XCTAssertEqual(line.expandedRopeGroup, .images)
        XCTAssertEqual(line.ropePresentation.slotIDs[1], arrival)
        XCTAssertEqual(line.hangingX(for: arrival, width: 1920), start)
        line.toggleRopeGroup(.images)
        XCTAssertEqual(line.ropePresentation.groups.first { $0.kind == .images }?.cover.id, arrival)
        line.drop(arrival, quietly: true, animated: false)
        XCTAssertEqual(line.ropePresentation.groups.first { $0.kind == .images }?.cover.id, newest)
        line.toggleRopeGroup(.images)
        XCTAssertEqual(line.hangingX(for: newest, width: 1920), start)
    }

    @MainActor func testIndependentRulesFoldOnlyAboveThresholdAndPreserveMixedOrder() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line

        for _ in 0..<4 { try fixture.hangImage(); fixture.hangNote() }
        let original = line.items.map(\.id)
        XCTAssertEqual(line.ropePresentation.slotIDs, original)
        try fixture.hangImage()
        XCTAssertEqual(line.ropePresentation.groups.map(\.kind), [.images])
        fixture.hangNote()
        XCTAssertEqual(line.ropePresentation.slotIDs, [RopeGroupKind.images.id, RopeGroupKind.notes.id])
        XCTAssertEqual(line.ropePresentation.groups.map { $0.cover.id }, line.items.suffix(2).map(\.id))

        line.setFolding(.init(enabled: false, threshold: 4), for: .images)
        XCTAssertEqual(line.ropePresentation.groups.map(\.kind), [.notes])
        line.setFolding(.init(), for: .images)
        line.setFolding(.init(enabled: false, threshold: 8), for: .notes)
        XCTAssertEqual(line.ropePresentation.groups.map(\.kind), [.images])

        line.setFolding(.init(enabled: false), for: .images)
        XCTAssertEqual(line.ropePresentation.slotIDs, line.items.map(\.id))
        let reopened = Line(restoring: false, gusts: false, defaults: fixture.defaults)
        XCTAssertEqual(reopened.foldingRules[.notes], .init(enabled: false, threshold: 8))
        XCTAssertEqual(reopened.foldingRules[.images], .init(enabled: false))
    }

    @MainActor func testExpandedGroupTakesRealSlotsAndResetsOnNextReveal() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line
        line.visibleCount = 3
        line.revealed = true
        for _ in 0..<5 { try fixture.hangImage(); fixture.hangNote() }
        let imageIDs = line.items.filter { $0.ropeGroupKind == .images }.map(\.id)
        let first = try XCTUnwrap(imageIDs.first)
        let last = try XCTUnwrap(imageIDs.last)
        XCTAssertEqual(line.hangingX(for: first, width: 1200), line.hangingX(for: last, width: 1200))
        line.scroll(by: 500)
        XCTAssertEqual(line.scroll, 0)

        line.toggleRopeGroup(.images)
        XCTAssertEqual(line.expandedRopeGroup, .images)
        XCTAssertEqual(line.ropePresentation.slotIDs, imageIDs.reversed() + [RopeGroupKind.notes.id])
        XCTAssertEqual(line.ropePresentation.index(for: RopeGroupKind.images.id), line.ropePresentation.index(for: last))
        XCTAssertLessThan(line.hangingX(for: last, width: 1200), line.hangingX(for: first, width: 1200))
        line.move(first, before: last)
        XCTAssertEqual(line.ropePresentation.groups.first?.cover.id, first)
        XCTAssertEqual(line.ropePresentation.slotIDs.first, first)
        line.move(first, after: last)
        XCTAssertEqual(line.ropePresentation.slotIDs.prefix(2), [last, first])
        line.scroll(by: -10_000)
        XCTAssertEqual(line.scroll, 0)

        try fixture.hangImage()
        XCTAssertEqual(line.ropePresentation.groups.first?.members.count, 6)
        XCTAssertEqual(line.expandedRopeGroup, .images)
        line.toggleRopeGroup(.notes)
        XCTAssertEqual(line.expandedRopeGroup, .notes)
        let noteIDs = line.items.compactMap(\.noteID)
        XCTAssertEqual(line.ropePresentation.slotIDs, [RopeGroupKind.images.id] + noteIDs.reversed())
        fixture.hangNote()
        XCTAssertEqual(line.ropePresentation.slotIDs[1], line.items.last?.noteID)
        XCTAssertGreaterThan(line.hangingX(for: try XCTUnwrap(line.items.last?.id), width: 1200), 0)
        line.drop(try XCTUnwrap(line.items.last?.id), quietly: true, animated: false)
        line.revealed = false
        line.revealed = true
        XCTAssertNil(line.expandedRopeGroup)

        line.toggleRopeGroup(.notes)
        let note = try XCTUnwrap(line.items.first(where: { $0.noteID != nil }))
        line.drop(note.id, quietly: true, animated: false)
        XCTAssertNil(line.expandedRopeGroup)
        XCTAssertFalse(line.ropePresentation.groups.contains { $0.kind == .notes })
    }

    @MainActor func testStandaloneCardDropsOnTheRequestedSideOfAnExpandedStack() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line
        for _ in 0..<5 { try fixture.hangImage() }
        let images = line.items.reversed().map(\.id)
        fixture.hangNote()
        let note = try XCTUnwrap(line.items.last?.noteID)
        line.toggleRopeGroup(.images)
        line.move(note, before: images[0])
        XCTAssertEqual(line.ropePresentation.slotIDs, [note] + images)
        line.move(note, after: images[4])
        XCTAssertEqual(line.ropePresentation.slotIDs, images + [note])
        line.toggleRopeGroup(.images)
        XCTAssertEqual(line.ropePresentation.slotIDs, [RopeGroupKind.images.id, note])
    }

    @MainActor func testSideActionsRespectExpandedOrderAndDoNotSplitTheOtherStack() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line
        for _ in 0..<5 { try fixture.hangImage(); fixture.hangNote() }
        let images = line.items.filter { $0.ropeGroupKind == .images }.map(\.id)
        let notes = line.items.compactMap(\.noteID)
        line.toggleRopeGroup(.images)
        XCTAssertEqual(line.neighbours(of: images[2], toTheLeft: true).map(\.id), [images[4], images[3]])
        XCTAssertEqual(line.neighbours(of: images[2], toTheLeft: false).map(\.id), [images[1], images[0]] + notes.reversed())
        XCTAssertTrue(line.neighbours(of: images[4], toTheLeft: true).isEmpty)
        let batch = try XCTUnwrap(line.beginScreenshotClear())
        line.finishScreenshotClear(batch.id)
        XCTAssertEqual(line.undoScreenshotClear(), images.count)
        XCTAssertEqual(line.ropePresentation.groups.first?.cover.id, images.last)
        line.toggleRopeGroup(.images)
        XCTAssertEqual(line.ropePresentation.slotIDs, images.reversed() + [RopeGroupKind.notes.id])
    }

    @MainActor func testCollapsedImagesClearAsOneSlotAndUndoKeepsOriginalOrder() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line
        for _ in 0..<5 { try fixture.hangImage(); fixture.hangNote() }
        let original = line.items.map(\.id)
        let batch = try XCTUnwrap(line.beginScreenshotClear())
        XCTAssertEqual(batch.targetSlots, [RopeGroupKind.images.id])
        line.releaseScreenshotSlot(RopeGroupKind.images.id, in: batch.id)
        XCTAssertEqual(line.clearableScreenshotCount, 0)
        XCTAssertEqual(line.liveCount, 5)
        line.finishScreenshotClear(batch.id)
        XCTAssertEqual(line.undoScreenshotClear(), 5)
        XCTAssertEqual(line.items.map(\.id), original)
        XCTAssertEqual(line.ropePresentation.groups.map(\.kind), [.images, .notes])
    }

    @MainActor func testNativeGroupCardAcceptsFirstClickAndDispatchesToLine() throws {
        _ = NSApplication.shared
        let fixture = try Fixture()
        defer { fixture.clean() }
        let line = fixture.line
        for _ in 0..<5 { fixture.hangNote() }
        let group = try XCTUnwrap(line.ropePresentation.groups.first)
        let host = NSHostingView(rootView: RopeGroupCard(group: group, revealed: false) { line.toggleRopeGroup(.notes) })
        host.frame = NSRect(x: 0, y: 0, width: Layout.cardWidth, height: Layout.panelHeight)
        host.layoutSubtreeIfNeeded()

        func buttons(in view: NSView) -> [NSButton] {
            (view as? NSButton).map { [$0] } ?? view.subviews.flatMap { buttons(in: $0) }
        }
        let button = try XCTUnwrap(buttons(in: host).first)
        XCTAssertEqual(button.accessibilityIdentifier(), "rope.group.notes")
        XCTAssertEqual(button.frame.width, Layout.cardWidth - 24 + 2 * Frame.inset)
        let coverWidth = button.frame.width - 2 * Frame.inset
        let coverHeight = button.frame.height - 2 * Frame.inset
        let thumbnail = group.cover.thumb.size
        XCTAssertEqual(coverWidth / coverHeight, thumbnail.width / thumbnail.height, accuracy: 0.01)
        XCTAssertTrue(button.acceptsFirstMouse(for: nil))
        XCTAssertTrue(button.hitTest(NSPoint(x: button.frame.midX, y: button.frame.midY)) === button)
        button.performClick(nil)
        XCTAssertEqual(line.expandedRopeGroup, .notes)

        let expanded = try XCTUnwrap(line.ropePresentation.groups.first)
        let expandedHost = NSHostingView(rootView: PeggedView(item: expanded.cover, line: line, expandedGroup: expanded))
        expandedHost.frame = host.frame
        expandedHost.layoutSubtreeIfNeeded()
        let collapse = try XCTUnwrap(buttons(in: expandedHost).first)
        XCTAssertEqual(collapse.accessibilityIdentifier(), "rope.group.notes")
        XCTAssertLessThan(collapse.frame.width, button.frame.width)

        var openedNote: UUID?
        line.onOpenNote = { openedNote = $0 }
        func grabView(in view: NSView) -> GrabView? {
            if let grab = view as? GrabView { return grab }
            return view.subviews.compactMap { grabView(in: $0) }.first
        }
        XCTAssertTrue(try XCTUnwrap(grabView(in: expandedHost)).accessibilityPerformPress())
        XCTAssertEqual(openedNote, expanded.cover.noteID)
        collapse.performClick(nil)
        XCTAssertNil(line.expandedRopeGroup)
    }

    @MainActor private final class Fixture {
        let directory = (ProcessInfo.processInfo.environment["LINENOTES_TEST_OUTPUT_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent(UUID().uuidString)
        let domain = "rope-folding-tests." + UUID().uuidString
        let defaults: UserDefaults
        let line: Line
        let thumbnail = NSImage(size: CGSize(width: 405, height: 280))
        let png: Data
        var images = 0

        init() throws {
            defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
            line = Line(restoring: false, gusts: false, defaults: defaults)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 24,
                                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                        isPlanar: false, colorSpaceName: .deviceRGB,
                                                        bytesPerRow: 0, bitsPerPixel: 0))
            png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        func hangImage() throws {
            let url = directory.appendingPathComponent("sample-\(images).png")
            images += 1
            try png.write(to: url)
            XCTAssertNotNil(line.hang(url, quietly: true))
        }

        func hangNote() { line.hangNote(UUID(), thumbnail: thumbnail, quietly: true) }

        func clean() {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
