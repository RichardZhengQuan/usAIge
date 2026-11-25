import AppKit
import SwiftUI

@main
struct UsAIgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(AppLanguage.defaultsKey) private var language = AppLanguage.system

    var body: some Scene {
        Settings {
            Group {
                if #available(macOS 14.0, *) {
                    HUDSettingsRootView(
                        settings: appDelegate.settings,
                        store: appDelegate.store,
                        launchAtLogin: appDelegate.launchAtLogin,
                        updateController: appDelegate.updateController,
                        relaySync: appDelegate.relaySync,
                        localToolStatus: appDelegate.localToolStatus,
                        navigation: appDelegate.settingsNavigation,
                        refreshWorkspace: { appDelegate.refreshWorkspace() },
                        addWorkspaceFolder: { appDelegate.addWorkspaceFolder() }
                    )
                } else {
                    LegacyHUDSettingsRootView(
                        settings: appDelegate.settings,
                        store: appDelegate.store,
                        launchAtLogin: appDelegate.launchAtLogin,
                        updateController: appDelegate.updateController,
                        relaySync: appDelegate.relaySync,
                        liveWork: appDelegate.liveWork
                    )
                    .modifier(SettingsUpdateRowReader(navigation: appDelegate.settingsNavigation))
                    .frame(width: 520, height: 580)
                }
            }
            .appLanguageEnvironment()
        }
        .commands {
            settingsCommands
            // Some SwiftPM builds omit these default menu groups. Use the
            // native AppKit actions in the app's own command groups.
            CommandGroup(replacing: .appTermination) {
                Button(AppLanguage.text("Quit usAIge", locale: language.locale)) { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
            // A menu item added through AppKit at launch doesn't survive
            // SwiftUI rebuilding the menu bar, so this one is declared here.
            CommandGroup(after: .appInfo) {
                Button(AppLanguage.text("Open usAIge", locale: language.locale)) { appDelegate.showMainWindow() }
                    .keyboardShortcut("0", modifiers: .command)
            }
            CommandGroup(replacing: .newItem) {
                Button(AppLanguage.text("Open usAIge", locale: language.locale)) { appDelegate.showMainWindow() }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(replacing: .saveItem) {
                Button(AppLanguage.text("Close", locale: language.locale)) {
                    NSApp.sendAction(#selector(NSWindow.performClose(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("w", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Button(AppLanguage.text("Refresh", locale: language.locale)) { appDelegate.refresh() }
                    .keyboardShortcut("r", modifiers: .command)
                if #available(macOS 14.0, *) {
                    Divider()
                    pageCommands
                }
            }
        }
    }

    @available(macOS 14.0, *)
    private var pageCommands: some View {
        let pages = MainRootView.modernGroups.flatMap(\.pages)
        return ForEach(Array(pages.prefix(9).enumerated()), id: \.element) { index, page in
            Button(AppLanguage.text(page.title, locale: language.locale)) { appDelegate.showPage(page) }
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
        }
    }

    // Both branches have the same command type. Older systems keep SwiftUI's
    // native Settings item; an empty additive group leaves it untouched.
    private var settingsCommands: some Commands {
        if #available(macOS 14.0, *) {
            return CommandGroup(replacing: .appSettings) { settingsCommandContent }
        } else {
            return CommandGroup(after: .appSettings) { settingsCommandContent }
        }
    }

    @ViewBuilder
    private var settingsCommandContent: some View {
        if #available(macOS 14.0, *) {
            Button(AppLanguage.text("Settings…", locale: language.locale)) { appDelegate.showSettings() }
                .keyboardShortcut(",", modifiers: .command)
        }
    }
}
