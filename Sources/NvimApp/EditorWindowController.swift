import AppKit
import SwiftTerm

/// Default colors match Neovim's built-in dark theme (NvimDarkGrey2 / NvimLightGrey2).
private let defaultBackground = NSColor(srgbRed: 0x14 / 255, green: 0x16 / 255, blue: 0x1B / 255, alpha: 1)
private let defaultForeground = NSColor(srgbRed: 0xE0 / 255, green: 0xE2 / 255, blue: 0xEA / 255, alpha: 1)

/// A terminal view that reports whenever the screen contents change.
final class NvimTerminalView: LocalProcessTerminalView {
    var onScreenChanged: (() -> Void)?
    var onUserInput: (() -> Void)?
    /// Called with (rows, columns) when Neovim asks to resize the terminal (`CSI 8 ; rows ; cols t`),
    /// which it does when 'lines' or 'columns' is set. SwiftTerm itself ignores the request.
    var onResizeRequest: ((Int, Int) -> Void)?
    private var syncScheduled = false

    override func dataReceived(slice: ArraySlice<UInt8>) {
        if onResizeRequest != nil { scanForResizeRequests(slice) }
        super.dataReceived(slice: slice)
    }

    private func scanForResizeRequests(_ data: ArraySlice<UInt8>) {
        var i = data.startIndex
        while let esc = data[i...].firstIndex(of: 0x1B) {
            i = esc + 1
            guard data.endIndex - esc > 5, data[esc + 1] == UInt8(ascii: "["), data[esc + 2] == UInt8(ascii: "8"),
                  data[esc + 3] == UInt8(ascii: ";") else { continue }
            var numbers = [0], j = esc + 4
            while j < data.endIndex, j - esc < 16 {
                let byte = data[j]
                if byte >= 0x30, byte <= 0x39 {
                    numbers[numbers.count - 1] = numbers[numbers.count - 1] * 10 + Int(byte - 0x30)
                } else if byte == UInt8(ascii: ";"), numbers.count == 1 {
                    numbers.append(0)
                } else {
                    break
                }
                j += 1
            }
            if j < data.endIndex, data[j] == UInt8(ascii: "t"), numbers.count == 2 {
                let (rows, cols) = (numbers[0], numbers[1])
                DispatchQueue.main.async { [weak self] in self?.onResizeRequest?(rows, cols) }
            }
        }
    }

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        super.send(source: source, data: data)
        onUserInput?()
    }

    override func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        guard !syncScheduled else { return }
        syncScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.syncScheduled = false
            self?.onScreenChanged?()
        }
    }
}

/// Fills the transparent title bar area. AppKit routes title bar clicks to the content view when the
/// title bar is transparent, so drag-to-move and double-click-to-zoom have to be handled here.
final class TitlebarDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if event.clickCount == 2 {
            // Honor System Settings › Desktop & Dock › "Double-click a window's title bar to".
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": window.performMiniaturize(nil)
            case "None": break
            default: window.performZoom(nil)
            }
        } else {
            window.performDrag(with: event)
        }
    }
}

/// The window's content view; accepts files dragged in from Finder.
final class FileDropView: NSView {
    var onDropFiles: (([URL]) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = fileURLs(sender)
        guard !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }
}

/// One window hosting one Neovim process.
final class EditorWindowController: NSWindowController, NSWindowDelegate, LocalProcessTerminalViewDelegate {
    private let terminal: NvimTerminalView
    private(set) var hasExited = false
    var onClose: ((EditorWindowController) -> Void)?
    /// Called when the user answers Neovim's quit prompt and Neovim keeps running (e.g. Cancel).
    var onQuitCancelled: (() -> Void)?
    private var quitRequested = false
    /// Called when this window becomes the active editor (target for opened files).
    var onBecameActive: ((EditorWindowController) -> Void)?
    /// Called when files could not be handed to this window's Neovim, so they open elsewhere.
    var onOpenFailed: (([URL]) -> Void)?

    /// Neovim listens here so the app can open files in it as buffers.
    private let socketPath: String
    private static var windowCount = 0

    /// Lines per classic mouse-wheel notch: the user's own `mousescroll` "ver:" value, read
    /// from Neovim once its config has loaded (see `scrollSetup`).
    private var linesPerWheelNotch = 3
    private var wheelMonitor: Any?

    /// Runs after the user's config. Neovim then scrolls one line per wheel event so trackpad
    /// scrolling tracks the fingers 1:1; the user's chosen step is kept for mouse-wheel notches.
    private static let scrollSetup = """
    lua local v = vim.o.mousescroll; vim.g.nvimapp_wheel_lines = tonumber(v:match('ver:(%d+)')) or 3; \
    vim.o.mousescroll = 'ver:1,hor:' .. (v:match('hor:(%d+)') or '6')
    """

    /// Reports 'guifont' and 'linespace' to the app whenever they are set, including values the
    /// user's config set before this ran. Sent as a private OSC escape sequence through the TUI.
    private static let guiSetup = """
    lua local function send(name) local s = '\\27]\(guiOscCode);' .. name .. '=' .. tostring(vim.o[name]) .. '\\7'; \
    if vim.api.nvim_ui_send then vim.api.nvim_ui_send(s) else vim.fn.chansend(vim.v.stderr, s) end end; \
    vim.api.nvim_create_autocmd('OptionSet', { pattern = { 'guifont', 'linespace' }, \
    callback = function(a) send(a.match) end }); \
    if vim.o.guifont ~= '' then send('guifont') end; if vim.o.linespace ~= 0 then send('linespace') end
    """
    private static let guiOscCode = 7717

    /// The font named by Neovim's 'guifont', overriding the app-wide font in this window.
    private(set) var guiFont: NSFont?
    /// Neovim's 'linespace': extra pixels between lines.
    private var lineSpace = 0

    private var chromeColor = defaultBackground

    init(files: [URL]) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.tabbingMode = .automatic
        window.tabbingIdentifier = "NvimEditor"
        window.minSize = NSSize(width: 360, height: 220)
        window.isReleasedWhenClosed = false
        window.title = files.first?.lastPathComponent ?? "Neovim"
        if files.count == 1 { window.representedURL = files[0] }

        let dropView = FileDropView(frame: window.contentView!.bounds)
        window.contentView = dropView

        Self.windowCount += 1
        socketPath = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("nvimapp-\(getpid())-\(Self.windowCount).sock")

        terminal = NvimTerminalView(frame: dropView.bounds)
        super.init(window: window)
        dropView.onDropFiles = { [weak self] urls in self?.openFiles(urls) }

        window.delegate = self
        setUpTerminal(in: window)
        applyChromeColor(defaultBackground)

        window.center()
        window.setFrameAutosaveName("NvimEditorWindow")

        NotificationCenter.default.addObserver(
            self, selector: #selector(fontChanged), name: .terminalFontChanged, object: nil
        )

        launchNeovim(files: files)
        installWheelMonitor()
        fetchWheelStep()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
    }

    // MARK: Setup

    private func setUpTerminal(in window: NSWindow) {
        terminal.processDelegate = self
        terminal.font = FontSettings.shared.font
        terminal.nativeBackgroundColor = defaultBackground
        terminal.nativeForegroundColor = defaultForeground
        terminal.caretColor = defaultForeground
        terminal.optionAsMetaKey = true
        terminal.notifyUpdateChanges = true
        terminal.onScreenChanged = { [weak self] in self?.syncChromeToScreen() }
        terminal.onUserInput = { [weak self] in self?.checkQuitAnswered() }
        terminal.onResizeRequest = { [weak self] rows, cols in self?.resizeWindow(rows: rows, cols: cols) }
        terminal.getTerminal().registerOscHandler(code: Self.guiOscCode) { [weak self] data in
            guard let text = String(bytes: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { self?.handleGuiOption(text) }
        }
        // Neovim draws its own scrolling; hide the terminal's scrollback scroller.
        terminal.subviews.compactMap { $0 as? NSScroller }.forEach { $0.isHidden = true }

        let content = window.contentView!
        terminal.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(terminal)

        // Sit just below the transparent title bar, with a small breathing margin.
        let titlebarGuide = window.contentLayoutGuide as! NSLayoutGuide
        let titlebar = TitlebarDragView()
        titlebar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(titlebar)
        NSLayoutConstraint.activate([
            titlebar.topAnchor.constraint(equalTo: content.topAnchor),
            titlebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            titlebar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            titlebar.bottomAnchor.constraint(equalTo: titlebarGuide.topAnchor),
            terminal.topAnchor.constraint(equalTo: titlebarGuide.topAnchor),
            terminal.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 6),
            terminal.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -6),
            terminal.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -4),
        ])
        window.initialFirstResponder = terminal
    }

    private func launchNeovim(files: [URL]) {
        let userShell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let shellName = (userShell as NSString).lastPathComponent
        // Use a login shell so PATH matches what the user gets in Terminal.
        let shell = ["zsh", "bash", "sh"].contains(shellName) ? userShell : "/bin/zsh"

        let script = """
        PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
        command -v nvim >/dev/null 2>&1 && exec nvim --listen "$NVIMAPP_SOCKET" -c "$NVIMAPP_SCROLL_SETUP" -c "$NVIMAPP_GUI_SETUP" "$@"
        printf '\\n  Neovim (nvim) was not found on your PATH.\\n\\n  Install it with:  brew install neovim\\n\\n  Press Return to close.'
        read _
        """

        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "NvimApp"
        env["NVIMAPP_SOCKET"] = socketPath
        env["NVIMAPP_SCROLL_SETUP"] = Self.scrollSetup
        env["NVIMAPP_GUI_SETUP"] = Self.guiSetup
        unlink(socketPath)
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        let envList = env.map { "\($0.key)=\($0.value)" }

        let workingDirectory: String
        if let first = files.first {
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir)
            workingDirectory = isDir.boolValue ? first.path : first.deletingLastPathComponent().path
        } else {
            workingDirectory = FileManager.default.homeDirectoryForCurrentUser.path
        }

        terminal.startProcess(
            executable: shell,
            args: ["-l", "-c", script, "nvim"] + files.map(\.path),
            environment: envList,
            execName: "-\(shellName)",
            currentDirectory: workingDirectory
        )
    }

    // MARK: Scrolling

    /// Trackpads send precise pixel deltas, which the terminal converts to one wheel event per
    /// line of finger travel. Classic mouse wheels send whole notches; repeat those so a notch
    /// still scrolls the user's configured number of lines.
    private func installWheelMonitor() {
        wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, event.window === self.window, !event.hasPreciseScrollingDeltas,
                  self.linesPerWheelNotch > 1 else { return event }
            for _ in 0..<self.linesPerWheelNotch { self.terminal.scrollWheel(with: event) }
            return nil
        }
    }

    private func fetchWheelStep() {
        let socket = socketPath
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for _ in 0..<100 {  // Neovim may still be starting; give it up to ~10s.
                if let lines = NvimRPC.evalInt("get(g:, 'nvimapp_wheel_lines', -1)", socketPath: socket), lines > 0 {
                    DispatchQueue.main.async { self?.linesPerWheelNotch = lines }
                    return
                }
                usleep(100_000)
            }
        }
    }

    // MARK: Opening files

    /// Open files as buffers in this window's Neovim and bring the window forward.
    func openFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !hasExited else { onOpenFailed?(urls); return }
        window?.makeKeyAndOrderFront(nil)
        let socket = socketPath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let delivered = NvimRPC.openFiles(urls.map(\.path), socketPath: socket)
            if !delivered {
                DispatchQueue.main.async { self?.onOpenFailed?(urls) }
            }
        }
    }

    // MARK: Chrome color

    /// Match the title bar and margins to Neovim's background. Samples cells along both edges
    /// of the editing area and uses the most common background color.
    private func syncChromeToScreen() {
        let term = terminal.getTerminal()
        guard term.rows > 4, term.cols > 1 else { return }
        var counts: [Attribute.Color: Int] = [:]
        for row in stride(from: 1, to: term.rows - 2, by: max(1, term.rows / 8)) {
            for col in [0, term.cols - 1] {
                if let bg = term.getCharData(col: col, row: row)?.attribute.bg { counts[bg, default: 0] += 1 }
            }
        }
        guard let dominant = counts.max(by: { $0.value < $1.value })?.key else { return }
        let color: NSColor
        if case .trueColor(let r, let g, let b) = dominant {
            color = NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        } else {
            color = defaultBackground
        }
        if color != chromeColor { applyChromeColor(color) }
    }

    private func applyChromeColor(_ color: NSColor) {
        chromeColor = color
        terminal.nativeBackgroundColor = color
        guard let window else { return }
        window.backgroundColor = color
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        window.appearance = NSAppearance(named: luminance < 0.5 ? .darkAqua : .aqua)
    }

    // MARK: Fonts

    @objc private func fontChanged() {
        if guiFont == nil { applyFont() }
    }

    /// The font this window draws with: 'guifont' if set, otherwise the app-wide font.
    var currentFont: NSFont { guiFont ?? FontSettings.shared.font }

    private func applyFont() {
        let font = currentFont
        if terminal.font != font { terminal.font = font }
        // 'linespace' is in pixels; the terminal takes a multiplier of the font's natural height.
        let natural = ceil(font.ascender - font.descender + font.leading)
        let spacing = natural > 0 ? max(0.5, (natural + CGFloat(lineSpace)) / natural) : 1
        if abs(terminal.lineSpacing - spacing) > 0.001 { terminal.lineSpacing = spacing }
    }

    /// Resizes the window to fit `rows` × `cols` cells, keeping its top-left corner, as GUI Vims
    /// do for `:set lines=… columns=…`. Neovim then picks up the size the window actually got.
    private func resizeWindow(rows: Int, cols: Int) {
        guard let window, !window.styleMask.contains(.fullScreen), rows > 0, cols > 0 else { return }
        let term = terminal.getTerminal()
        guard term.rows > 0, term.cols > 0, rows != term.rows || cols != term.cols else { return }
        // The scroller is hidden, so the optimal frame is exactly cols × rows cells.
        let cells = terminal.getOptimalFrameSize()
        let dw = CGFloat(cols - term.cols) * cells.width / CGFloat(term.cols)
        let dh = CGFloat(rows - term.rows) * cells.height / CGFloat(term.rows)
        var frame = window.frame
        frame.size.width = max(window.minSize.width, frame.width + dw)
        frame.size.height = max(window.minSize.height, frame.height + dh)
        frame.origin.y = window.frame.maxY - frame.height
        if let visible = window.screen?.visibleFrame {
            frame.size.width = min(frame.width, visible.width)
            frame.size.height = min(frame.height, visible.height)
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }
        window.setFrame(frame, display: true)
    }

    /// Handles `name=value` sent by `guiSetup` when Neovim sets 'guifont' or 'linespace'.
    private func handleGuiOption(_ text: String) {
        guard let eq = text.firstIndex(of: "=") else { return }
        let name = text[..<eq], value = String(text[text.index(after: eq)...])
        switch name {
        case "guifont":
            if value.isEmpty {
                guiFont = nil
            } else if value == "*" {
                // As in gVim, `:set guifont=*` opens the font picker.
                setGuiFont(currentFont)
                NSApp.sendAction(#selector(AppDelegate.showFontPanel(_:)), to: nil, from: self)
                return
            } else if let font = GuiFont.parse(value, current: currentFont) {
                guiFont = font
            } else {
                let socket = socketPath
                DispatchQueue.global(qos: .utility).async {
                    NvimRPC.execLua("vim.notify('E596: Invalid font(s): ' .. ..., vim.log.levels.ERROR)",
                                    args: [value], socketPath: socket)
                }
                return
            }
        case "linespace":
            lineSpace = Int(value) ?? 0
        default:
            return
        }
        applyFont()
    }

    /// Changes this window's 'guifont' from the app (Font panel, ⌘+, ⌘-) and tells Neovim, so
    /// `:set guifont?` shows the font in use.
    func setGuiFont(_ font: NSFont) {
        guiFont = font
        applyFont()
        let socket = socketPath, value = GuiFont.describe(font)
        DispatchQueue.global(qos: .utility).async {
            NvimRPC.execLua("vim.o.guifont = ...", args: [value], socketPath: socket)
        }
    }

    // MARK: Closing

    /// Ask Neovim to quit; it prompts for unsaved changes. The window closes when nvim exits.
    func requestQuit() {
        guard !hasExited else { window?.close(); return }
        window?.makeKeyAndOrderFront(nil)
        // <C-\><C-n> reaches Normal mode from any mode (including :terminal).
        terminal.send(txt: "\u{1c}\u{0e}:confirm qa\r")
        quitRequested = true  // set after sending, so our own keystrokes don't count as an answer
    }

    /// After a quit request, the first input the user sends answers Neovim's prompt. If Neovim is
    /// still running shortly afterwards, the quit was cancelled.
    private func checkQuitAnswered() {
        guard quitRequested else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.quitRequested, !self.hasExited else { return }
            self.quitRequested = false
            self.onQuitCancelled?()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if hasExited { return true }
        requestQuit()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        if !hasExited { terminal.terminate() }
        unlink(socketPath)
        onClose?(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        window?.makeFirstResponder(terminal)
        onBecameActive?(self)
    }

    // MARK: LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        guard !title.isEmpty else { return }
        window?.title = title
        window?.representedURL = nil
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.hasExited = true
            self.window?.close()
        }
    }
}
