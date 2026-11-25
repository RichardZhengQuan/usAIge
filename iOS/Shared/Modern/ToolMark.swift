import Foundation
import SwiftUI
import UIKit

/// The vendor's own mark where available, or the SF Symbol the Mac chose.
enum ToolMarkKind: Equatable, Sendable {
    case chatGPT
    case claude
    case cursor
    case grok
    case gemini
    case jetBrains
    case windsurf
    case githubCopilot
    case cline
    case openCode
    case symbol(String)

    static let fallbackSymbol = "sparkles"

    init(toolName: String, symbolName: String?) {
        let name = toolName.lowercased()
        if name.contains("chatgpt") || name.contains("codex") || name.contains("openai") {
            self = .chatGPT
        } else if name.contains("claude") {
            self = .claude
        } else if name.contains("cursor") {
            self = .cursor
        } else if name.contains("grok") {
            self = .grok
        } else if name.contains("gemini") {
            self = .gemini
        } else if name.contains("jetbrains") {
            self = .jetBrains
        } else if name.contains("windsurf") {
            self = .windsurf
        } else if name.contains("copilot") {
            self = .githubCopilot
        } else if name.range(of: #"\bcline\b"#, options: .regularExpression) != nil {
            self = .cline
        } else if name.contains("opencode") {
            self = .openCode
        } else {
            self = .symbol(Self.validSymbolName(symbolName))
        }
    }

    var assetName: String? {
        switch self {
        case .chatGPT: "ToolMarkChatGPT"
        case .claude: "ToolMarkClaude"
        case .cursor: "ToolMarkCursor"
        case .grok: "ToolMarkGrok"
        case .gemini: "ToolMarkGemini"
        case .jetBrains: "ToolMarkJetBrains"
        case .windsurf: "ToolMarkWindsurf"
        case .githubCopilot: "ToolMarkGitHubCopilot"
        case .cline: "ToolMarkCline"
        case .openCode: "ToolMarkOpenCode"
        case .symbol: nil
        }
    }

    var badgeAssetName: String? { assetName.map { "\($0)Badge" } }

    // Balance the artwork's built-in margins and visual weight within the same frame.
    fileprivate var assetScale: CGFloat {
        switch self {
        case .chatGPT, .symbol: 1
        case .claude, .githubCopilot: 0.94
        case .cursor: 0.86
        case .grok, .windsurf: 0.96
        case .gemini: 0.92
        case .jetBrains: 0.82
        case .cline, .openCode: 0.90
        }
    }

    fileprivate static func validSymbolName(_ symbolName: String?) -> String {
        guard let name = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, UIImage(systemName: name) != nil else {
            return fallbackSymbol
        }
        return name
    }
}

/// Provider artwork for the app and for system-tinted widget surfaces.
struct ToolMark: View {
    enum Style {
        case badge
        case template
    }

    let kind: ToolMarkKind
    /// The symbol to use when the vendor mark can't be drawn here.
    var fallbackSymbol: String?
    let style: Style

    init(kind: ToolMarkKind, fallbackSymbol: String? = nil, style: Style = .template) {
        self.kind = kind
        self.fallbackSymbol = fallbackSymbol
        self.style = style
    }

    init(toolName: String, symbolName: String?, style: Style = .template) {
        self.init(kind: ToolMarkKind(toolName: toolName, symbolName: symbolName), fallbackSymbol: symbolName, style: style)
    }

    var body: some View {
        Group {
            switch style {
            case .badge: badge
            case .template: templateMark
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var badge: some View {
        if let name = kind.badgeAssetName, UIImage(named: name) != nil {
            Image(name)
                .resizable()
                .renderingMode(.original)
                .interpolation(.high)
                .scaledToFit()
        } else {
            templateMark
                .scaleEffect(0.62)
                .background(Color.primary.opacity(0.07), in: Circle())
        }
    }

    @ViewBuilder
    private var templateMark: some View {
        if let name = kind.assetName, UIImage(named: name) != nil {
            Image(name)
                .resizable()
                .renderingMode(.template)
                .interpolation(.high)
                .scaledToFit()
                .scaleEffect(kind.assetScale)
        } else if case .symbol(let name) = kind {
            symbol(name)
        } else {
            symbol(fallbackSymbol)
        }
    }

    private func symbol(_ name: String?) -> some View {
        Image(systemName: ToolMarkKind.validSymbolName(name))
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .padding(2)
    }
}

/// The circular badge at the head of each iPhone quota card.
struct ToolMarkTile: View {
    let kind: ToolMarkKind
    var fallbackSymbol: String?
    var size: CGFloat = 30

    var body: some View {
        ToolMark(kind: kind, fallbackSymbol: fallbackSymbol, style: .badge)
            .frame(width: size, height: size)
    }
}
