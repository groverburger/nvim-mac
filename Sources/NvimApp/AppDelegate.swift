import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controllers: [EditorWindowController] = []
    /// The editor window the user most recently worked in; files opened from Finder go here.
    private weak var lastActive: EditorWindowController?
    /// True while a quit is waiting for each Neovim to exit (after returning .terminateLater).
    private var terminationPending = false

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        NSWindow.allowsAutomaticWindowTabbing = true
    }

    /// Called at launch (when there are no files to open) and when the Dock icon is clicked with no windows.
    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        openWindow(files: [])
        return true
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }

    /// Files opened from Finder (double-click, Open With, Dock drop) become buffers in the
    /// current editor window, or a new window if there is none.
    func application(_ sender: NSApplication, open urls: [URL]) {
        if let target = activeEditor() {
            target.openFiles(urls)
        } else {
            openWindow(files: urls)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func activeEditor() -> EditorWindowController? {
        if let key = NSApp.keyWindow?.windowController as? EditorWindowController, !key.hasExited {
            return key
        }
        if let last = lastActive, !last.hasExited { return last }
        return controllers.last { !$0.hasExited }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Ask every Neovim to quit gracefully (it prompts about unsaved buffers). Replying "later"
    /// rather than cancelling keeps system restart/log out going once every window has closed.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = controllers.filter { !$0.hasExited }
        if running.isEmpty { return .terminateNow }
        if terminationPending { return .terminateLater }
        terminationPending = true
        running.forEach { $0.requestQuit() }
        return .terminateLater
    }

    private func finishPendingTermination(_ shouldTerminate: Bool) {
        guard terminationPending else { return }
        terminationPending = false
        NSApp.reply(toApplicationShouldTerminate: shouldTerminate)
    }

    // MARK: Windows

    func openWindow(files: [URL], asTabOf parent: NSWindow? = nil) {
        let controller = EditorWindowController(files: files)
        controller.onClose = { [weak self] closed in
            guard let self else { return }
            self.controllers.removeAll { $0 === closed }
            if self.controllers.isEmpty { self.finishPendingTermination(true) }
        }
        controller.onQuitCancelled = { [weak self] in
            self?.finishPendingTermination(false)
        }
        controller.onBecameActive = { [weak self] active in
            self?.lastActive = active
        }
        controller.onOpenFailed = { [weak self] urls in
            self?.openWindow(files: urls)
        }
        controllers.append(controller)

        if let parent, let window = controller.window {
            parent.addTabbedWindow(window, ordered: .above)
            window.makeKeyAndOrderFront(nil)
        } else {
            if let last = controllers.dropLast().last?.window, let window = controller.window {
                window.setFrame(last.frame, display: false)
                window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: last.frame.minX, y: last.frame.maxY)))
            }
            controller.showWindow(nil)
        }
    }

    @objc func newDocument(_ sender: Any?) {
        openWindow(files: [])
    }

    /// Enables the "+" button in the native tab bar and ⌘T.
    @objc func newWindowForTab(_ sender: Any?) {
        openWindow(files: [], asTabOf: NSApp.keyWindow)
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        openWindow(files: panel.urls)
    }

    // MARK: Fonts

    /// The key editor window, when it has its own font from 'guifont'. Font commands then
    /// change that window's 'guifont', as in MacVim; otherwise they change the app-wide font.
    private var guiFontEditor: EditorWindowController? {
        guard let editor = NSApp.keyWindow?.windowController as? EditorWindowController,
              !editor.hasExited, editor.guiFont != nil else { return nil }
        return editor
    }

    private func changeFontSize(_ size: (CGFloat) -> CGFloat) {
        if let editor = guiFontEditor {
            let font = editor.currentFont
            editor.setGuiFont(NSFontManager.shared.convert(font, toSize: size(font.pointSize)))
        } else {
            let font = FontSettings.shared.font
            FontSettings.shared.font = NSFontManager.shared.convert(font, toSize: size(font.pointSize))
        }
    }

    @objc func biggerFont(_ sender: Any?) { changeFontSize { min($0 + 1, FontSettings.maxSize) } }
    @objc func smallerFont(_ sender: Any?) { changeFontSize { max($0 - 1, FontSettings.minSize) } }
    @objc func resetFontSize(_ sender: Any?) { changeFontSize { _ in FontSettings.defaultSize } }

    @objc func showFontPanel(_ sender: Any?) {
        let manager = NSFontManager.shared
        manager.target = self
        manager.setSelectedFont(guiFontEditor?.currentFont ?? FontSettings.shared.font, isMultiple: false)
        manager.orderFrontFontPanel(sender)
    }

    @objc func changeFont(_ sender: NSFontManager?) {
        guard let sender else { return }
        if let editor = guiFontEditor {
            editor.setGuiFont(sender.convert(editor.currentFont))
        } else {
            FontSettings.shared.font = sender.convert(FontSettings.shared.font)
        }
    }
}
