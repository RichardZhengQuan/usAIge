import AppKit
import Foundation
import SwiftUI
import Testing
import Vision
@testable import UsageHUD

@Test func watchAppIconCentersItsNeedle() throws {
    let iconSet = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("iOS/App/Assets.xcassets/AppIcon.appiconset")
    let catalogData = try Data(contentsOf: iconSet.appendingPathComponent("Contents.json"))
    let catalog = try #require(JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
    let images = try #require(catalog["images"] as? [[String: Any]])
    let watchImage = try #require(images.first { $0["platform"] as? String == "watchos" })
    let filename = try #require(watchImage["filename"] as? String)

    let request = VNDetectContoursRequest()
    request.detectsDarkOnLight = false
    request.maximumImageDimension = 1024
    try VNImageRequestHandler(url: iconSet.appendingPathComponent(filename)).perform([request])
    let contours = try #require(request.results?.first).topLevelContours
    let center = CGPoint(x: 0.5, y: 0.5)
    let needle = try #require(contours.first { $0.normalizedPath.contains(center) })
    let bounds = needle.normalizedPath.boundingBoxOfPath
    #expect(abs(bounds.midX - center.x) <= 1.0 / 1024)
    #expect(abs(bounds.midY - center.y) <= 1.0 / 1024)
}

@Test func bundledProviderLogosHaveTransparentBackgrounds() throws {
    let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let marks = repoRoot.appendingPathComponent("Sources/UsageHUD/Resources/ToolMarks")
    let environment = [BundledToolMark.environmentKey: marks.path]
    let tools: [AIToolID] = [
        .chatGPT, .claude, .cursor, .grok, .gemini, .jetBrainsAI, .windsurf, .copilot, .cline, .openCodeGo,
    ]
    var fileNames: Set<String> = []
    for id in tools {
        let fileName = try #require(BundledToolMark.fileName(for: id))
        #expect(fileNames.insert(fileName).inserted)
        let url = try #require(BundledToolMark.url(for: id, environment: environment))
        let data = try Data(contentsOf: url)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        #expect(bitmap.pixelsWide == 256 && bitmap.pixelsHigh == 256)
        #expect(bitmap.hasAlpha)
        #expect(bitmap.colorAt(x: 128, y: 25)?.alphaComponent == 0)
        #expect(bitmap.colorAt(x: 25, y: 128)?.alphaComponent == 0)
        let samples = stride(from: 8, to: 256, by: 16).flatMap { y in
            stride(from: 8, to: 256, by: 16).compactMap { x in
                bitmap.colorAt(x: x, y: y)?.alphaComponent
            }
        }
        let covered = samples.filter { $0 > 0.5 }.count
        #expect(covered > 5)
        #expect(covered < samples.count / 2)
    }
    #expect(BundledToolMark.fileName(for: AIToolID(rawValue: "remote-tool")) == nil)
    #expect(BundledToolMark.url(for: .claude, environment: [:], bundle: Bundle(for: LocalToolTestAnchor.self)) == nil)
}

private final class LocalToolTestAnchor {}

@MainActor
@Test func providerLogoAdaptsToAppearanceOverTheSameBackground() throws {
    let tool = AIToolDescriptor.descriptor(for: .chatGPT)
    let host = NSHostingView(rootView: AIToolIcon(tool: tool, size: 64).background(Color(white: 0.5)))
    let bounds = NSRect(x: 0, y: 0, width: 64, height: 64)
    let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
    window.animationBehavior = .none
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    for appearance in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
        window.appearance = try #require(NSAppearance(named: appearance))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let background = try #require(
            bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 10)?.usingColorSpace(.sRGB)
        )
        #expect((0.4...0.6).contains(background.redComponent))
        let samples = stride(from: 0, to: bitmap.pixelsHigh, by: 4).flatMap { y in
            stride(from: 0, to: bitmap.pixelsWide, by: 4).compactMap { x in
                bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent
            }
        }
        if appearance == .aqua {
            #expect(samples.contains { $0 < 0.25 })
        } else {
            #expect(samples.contains { $0 > 0.75 })
        }
    }
}

/// Opt-in: renders every tool icon to PNG for a visual check.
///   USAIGE_RENDER_ICONS=/path/to/dir swift test --filter rendersToolGlyphs
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["USAIGE_RENDER_ICONS"] != nil))
func rendersToolGlyphsToPNG() throws {
    guard #available(macOS 13.0, *) else { return }
    let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["USAIGE_RENDER_ICONS"]!)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let variants: [(name: String, size: CGFloat, scheme: ColorScheme)] = [
        ("logo-light", 64, .light),
        ("logo-dark", 64, .dark),
        ("rail-light", 32, .light),
        ("rail-dark", 32, .dark),
    ]
    for id in AIToolID.builtInIDs {
        if BundledToolMark.url(for: id) != nil {
            let image = try #require(BundledToolMark.image(for: id))
            #expect(image.isTemplate)
        }
        for (variant, size, scheme) in variants {
            let view = AIToolIcon(tool: .descriptor(for: id), size: size)
                .padding(size / 8)
                .background(scheme == .light ? Color.white : Color.black)
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.nsImage)
            let tiff = try #require(image.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: tiff))
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: directory.appendingPathComponent("\(id.rawValue)-\(variant).png"))
        }
    }
}

/// Opt-in: renders the AI Tools settings page at the real window size so the
/// layout can be checked without launching the app.
///   USAIGE_RENDER_SETTINGS=/path/to/dir swift test --filter rendersAIToolsSettingsPage
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["USAIGE_RENDER_SETTINGS"] != nil))
func rendersAIToolsSettingsPage() throws {
    guard #available(macOS 14.0, *) else { return }
    let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["USAIGE_RENDER_SETTINGS"]!)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let defaults = UserDefaults(suiteName: "usaige.render.settings.\(UUID().uuidString)")!
    let settings = HUDSettings(defaults: defaults)
    let registry = LocalToolStatusRegistry()
    registry.report(.apiKeyOnly, for: .claude)
    registry.report(.connected, for: .cursor)
    registry.report(.connected, for: .grok)
    let navigation = SettingsNavigation()
    navigation.route = [.aiTools]
    func snapshot(_ id: String, _ name: String, _ tool: AIToolID, remaining: Double, minutes: Int) -> QuotaSnapshot {
        var value = QuotaSnapshot(
            id: id, displayName: name, usedPercent: 100 - remaining, remainingPercent: remaining,
            resetAt: Date().addingTimeInterval(3600), windowDurationMinutes: minutes, planType: "pro",
            updatedAt: Date()
        )
        value.toolID = tool
        return value
    }
    let snapshots = [
        snapshot("codex", "Codex", .chatGPT, remaining: 62, minutes: 300),
        snapshot("codex_bengalfox", "GPT-5.3-Codex-Spark", .chatGPT, remaining: 90, minutes: 300),
        snapshot("cursor", "Cursor models", .cursor, remaining: 33, minutes: 44_640),
        snapshot("cursor_other", "Other models", .cursor, remaining: 0, minutes: 44_640),
        snapshot("grok", "Weekly credits", .grok, remaining: 100, minutes: 10_080),
    ]
    settings.registerBuckets(snapshots)
    let view = HUDSettingsView(
        settings: settings,
        snapshots: snapshots,
        launchAtLogin: inertLaunchAtLogin(),
        updateController: UpdateController(),
        relaySync: RelaySyncController(defaults: defaults),
        localToolStatus: registry,
        navigation: navigation,
        refreshUsage: {}
    )
    .frame(width: 520, height: 580)
    // Form and ScrollView are AppKit-backed, so draw through a real hosting
    // view in an offscreen window rather than ImageRenderer.
    let hosting = NSHostingView(rootView: view)
    hosting.frame = NSRect(x: 0, y: 0, width: 520, height: 580)
    let window = NSWindow(
        contentRect: hosting.frame,
        styleMask: [.titled],
        backing: .buffered,
        defer: false
    )
    window.contentView = hosting
    window.orderBack(nil)
    for _ in 0..<6 { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    hosting.layoutSubtreeIfNeeded()
    let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    window.orderOut(nil)
    let png = try #require(bitmap.representation(using: .png, properties: [:]))
    try png.write(to: directory.appendingPathComponent("ai-tools-page.png"))
}
