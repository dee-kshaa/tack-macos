import AppKit
import Darwin
import SwiftUI

@main
struct TackMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var board = ScreenshotBoard.shared

    var body: some Scene {
        MenuBarExtra("Tack", systemImage: "pin.fill") {
            Button("Show screenshot strip") { FloatingStrip.shared.show() }
            if let latest = board.items.first {
                Button("Open latest screenshot") { NSWorkspace.shared.open(latest.url) }
            }
            Divider()
            Button("Settings…") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
            Button("Quit Tack") { NSApp.terminate(nil) }
        }

        Settings {
            SettingsView(board: board)
                .frame(width: 420, height: 300)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        ScreenshotBoard.shared.start()
    }
}

struct ScreenshotItem: Identifiable, Equatable {
    let url: URL
    var id: String { url.path }
}

@MainActor
final class ScreenshotBoard: ObservableObject {
    static let shared = ScreenshotBoard()
    @Published private(set) var items: [ScreenshotItem] = []
    @Published private(set) var folders: [URL] = []
    private var watchers: [DirectoryWatcher] = []
    private var suppressFirstReveal = true

    private let defaultsKey = "watchedScreenshotFolders"

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        let savedURLs = saved.map(URL.init(fileURLWithPath:))
        let defaults = [FileManager.default.homeDirectoryForCurrentUser.appending(path: "Desktop")]
        folders = deduplicated(defaults + savedURLs).filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func start() {
        watchers.forEach { $0.stop() }
        watchers = folders.map { folder in
            let watcher = DirectoryWatcher(url: folder) { [weak self] in
                Task { @MainActor in self?.refresh() }
            }
            watcher.start()
            return watcher
        }
        refresh()
    }

    func addFolder(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            // User-selected URLs may not need a security scope (for example, a folder
            // inside the app's container); retain those when readable.
            guard FileManager.default.isReadableFile(atPath: url.path) else { return }
            folders = deduplicated(folders + [url])
            persistAndRestart()
            return
        }
        folders = deduplicated(folders + [url])
        persistAndRestart()
        // Keep access for the lifetime of the process so the watcher can read it.
    }

    private func persistAndRestart() {
        UserDefaults.standard.set(folders.map(\.path), forKey: defaultsKey)
        start()
    }

    private func refresh() {
        let candidates = folders.flatMap { folder -> [URL] in
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )) ?? []
        }
        let screenshots = candidates.filter(Self.isScreenshot)
            .sorted { date($0) > date($1) }
        let next = Array(screenshots.prefix(12)).map(ScreenshotItem.init(url:))
        let changed = next != items
        items = next
        if changed, !next.isEmpty, !suppressFirstReveal { FloatingStrip.shared.show() }
        suppressFirstReveal = false
    }

    private func date(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private func deduplicated(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static func isScreenshot(_ url: URL) -> Bool {
        let extensions = Set(["png", "jpg", "jpeg", "heic", "tiff", "gif"])
        guard extensions.contains(url.pathExtension.lowercased()) else { return false }
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        return name.hasPrefix("screenshot") || name.hasPrefix("screen shot") ||
            name.hasPrefix("capture") || name.hasPrefix("截屏")
    }
}

final class DirectoryWatcher {
    private let url: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: Int32 = -1

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
    }

    func start() {
        descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main
        )
        watcher.setEventHandler(handler: onChange)
        watcher.setCancelHandler { [descriptor] in close(descriptor) }
        source = watcher
        watcher.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        descriptor = -1
    }

    deinit { stop() }
}

@MainActor
final class FloatingStrip {
    static let shared = FloatingStrip()
    private var panel: NSPanel?

    func show() {
        if panel == nil {
            let view = ScreenshotStripView(board: ScreenshotBoard.shared)
            let hosting = NSHostingView(rootView: view)
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 680, height: 118),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false
            )
            panel.contentView = hosting
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.hidesOnDeactivate = false
            self.panel = panel
        }
        guard let panel, let screen = NSScreen.main else { return }
        panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - panel.frame.width / 2,
                                     y: screen.frame.maxY - panel.frame.height - 8))
        panel.orderFrontRegardless()
    }
}

struct ScreenshotStripView: View {
    @ObservedObject var board: ScreenshotBoard

    var body: some View {
        HStack(spacing: 10) {
            if board.items.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.39, blue: 0.24))
                    Text("Tack is ready for your next screenshot")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            } else {
                ForEach(board.items.prefix(6)) { item in
                    Button {
                        NSWorkspace.shared.open(item.url)
                    } label: {
                        if let image = NSImage(contentsOf: item.url) {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                .frame(width: 92, height: 82).clipped().clipShape(RoundedRectangle(cornerRadius: 9))
                        } else {
                            Image(systemName: "photo").frame(width: 92, height: 82)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(item.url.lastPathComponent)
                    .contextMenu {
                        Button("Open") { NSWorkspace.shared.open(item.url) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                    }
                }
            }
            Button { panelOrderOut() } label: {
                Image(systemName: "xmark").padding(8)
            }.buttonStyle(.plain).help("Hide strip")
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.25)))
        .padding(5)
    }

    private func panelOrderOut() { FloatingStrip.shared.hide() }
}

extension FloatingStrip {
    func hide() { panel?.orderOut(nil) }
}

struct SettingsView: View {
    @ObservedObject var board: ScreenshotBoard

    var body: some View {
        Form {
            Section("Screenshot folders") {
                Text("New screenshots appear in a floating strip at the top of your screen.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(board.folders, id: \.path) { folder in
                    Label(folder.path, systemImage: "folder").lineLimit(1)
                }
                Button("Add screenshot folder…") {
                    let picker = NSOpenPanel()
                    picker.title = "Choose your screenshot folder"
                    picker.canChooseDirectories = true
                    picker.canChooseFiles = false
                    picker.allowsMultipleSelection = false
                    if picker.runModal() == .OK, let url = picker.url { board.addFolder(url) }
                }
                Button("Show strip now") { FloatingStrip.shared.show() }
            }
            Section {
                Text("Tack watches folders you choose and recognizes common screenshot filenames. Your screenshot files stay in place.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(20)
    }
}
