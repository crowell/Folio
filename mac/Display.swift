// The Mac is a display and input peripheral. The ARM guest owns the UI and the pixels.
import AppKit
import Darwin

private let width = 1264, height = 1680
private let shellSize = NSSize(width: width + 64, height: height + 64)
private let charcoal = NSColor(calibratedWhite: 0.115, alpha: 1)
private let ivory = NSColor(calibratedWhite: 0.98, alpha: 1)
private let ink = NSColor(calibratedWhite: 0.09, alpha: 1)

private func label(_ text: String, at point: NSPoint, font: NSFont, color: NSColor) {
    let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    let size = string.size()
    string.draw(at: NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
}

private func serif(_ size: CGFloat) -> NSFont {
    NSFont(name: "IowanOldStyle-Roman", size: size) ?? NSFont(name: "Georgia", size: size)!
}

private func dockIcon() -> NSImage {
    NSImage(size: NSSize(width: 256, height: 256), flipped: false) { _ in
        charcoal.setFill()
        NSBezierPath(roundedRect: NSRect(x: 17, y: 17, width: 222, height: 222),
                     xRadius: 49, yRadius: 49).fill()
        NSColor(calibratedWhite: 0.7, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 60, y: 43, width: 136, height: 162),
                     xRadius: 8, yRadius: 8).fill()
        ivory.setFill()
        NSBezierPath(roundedRect: NSRect(x: 60, y: 52, width: 136, height: 161),
                     xRadius: 8, yRadius: 8).fill()
        label("F", at: NSPoint(x: 127, y: 129), font: serif(136), color: ink)
        ink.setFill()
        let ribbon = NSBezierPath()
        ribbon.move(to: NSPoint(x: 162, y: 52))
        for point in [(162,32), (170,39), (178,32), (178,52)] {
            ribbon.line(to: NSPoint(x: point.0, y: point.1))
        }
        ribbon.close()
        ribbon.fill()
        return true
    }
}

private enum WireError: Error { case invalidFrame, unexpectedOutput }

// A high control bit repeats a sample. A low one copies literal samples.
// Validate both byte counts before publishing an immutable frame to AppKit.
private func decode(_ data: ArraySlice<UInt8>) throws -> CGImage {
    let size = width * height
    var pixels = Data(count: size)
    try pixels.withUnsafeMutableBytes { (dest: UnsafeMutableRawBufferPointer) in
        try data.withUnsafeBytes { source in
            var i = 0, j = 0
            while i < source.count {
                let packet = source[i]
                let n = Int(packet & 127) + 1
                i += 1
                guard j + n <= size/2 else { throw WireError.invalidFrame }
                if packet >= 128 {
                    guard i < source.count else { throw WireError.invalidFrame }
                    memset(dest.baseAddress! + j, Int32(source[i]), n)
                    i += 1
                } else {
                    guard i + n <= source.count else { throw WireError.invalidFrame }
                    memcpy(dest.baseAddress! + j, source.baseAddress! + i, n)
                    i += n
                }
                j += n
            }
            guard j == size/2 else { throw WireError.invalidFrame }
            // Invert the four-pixel predictor. Expand in reverse order in place.
            let p = dest.bindMemory(to: UInt8.self)
            for k in 2..<j { p[k] ^= p[k-2] }
            for k in (0..<j).reversed() {
                let packed = p[k]
                p[2*k+1] = (packed & 15) * 17
                p[2*k] = (packed >> 4) * 17
            }
        }
    }
    guard let provider = CGDataProvider(data: pixels as CFData),
          let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8,
                              bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider, decode: nil,
                              shouldInterpolate: true, intent: .defaultIntent) else {
        throw WireError.invalidFrame
    }
    return image
}

private final class SerialDisplay {
    private let process = Process()
    private let input = Pipe(), output = Pipe(), diagnostics = Pipe()
    private let errors = NSLock()
    private var log = Data()
    private var stopped = false, ready = false
    private let preference = "FolioReaderState.v1"
    private var clock: Timer?
    var onFrame: ((CGImage) -> Void)?
    var onFailure: ((String) -> Void)?

    func start() throws {
        let fm = FileManager.default
        let paths = ["/opt/local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        guard let qemu = paths.map({ $0 + "/qemu-system-arm" }).first(where: { fm.isExecutableFile(atPath: $0) }),
              let assets = Bundle.main.resourceURL else {
            throw NSError(domain: "Folio", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Folio needs qemu-system-arm in MacPorts, Homebrew or /usr/local/bin."
            ])
        }
        process.executableURL = URL(fileURLWithPath: qemu)
        process.arguments = ["-machine","virt","-cpu","cortex-a7","-m","256M","-nodefaults",
                             "-nic","none","-display","none","-monitor","none","-serial","stdio",
                             "-no-reboot","-kernel",assets.appendingPathComponent("vmlinuz-lts").path,
                             "-initrd",assets.appendingPathComponent("folio.cpio.gz").path,
                             "-append","console=ttyAMA0,115200 rdinit=/init panic=1 quiet loglevel=0 folio_display"]
        process.currentDirectoryURL = assets
        process.standardInput = input
        process.standardOutput = output
        process.standardError = diagnostics
        try process.run()
        DispatchQueue.global(qos: .utility).async { [self] in
            while true {
                let chunk = diagnostics.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                record(chunk)
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                try receive()
                DispatchQueue.main.async { self.fail("The emulator closed its display.") }
            } catch {
                DispatchQueue.main.async { self.fail("The emulator returned an unreadable screen.") }
            }
        }
    }

    private func record(_ bytes: Data) {
        errors.lock()
        log.append(bytes)
        if log.count > 4096 { log.removeFirst(log.count - 4096) }
        errors.unlock()
    }

    // The guest owns the state format. Reject embedded commands and bound its size.
    private func validState(_ payload: String) -> Bool {
        !payload.isEmpty && payload.utf8.count < 1500 && payload.utf8.allSatisfy {
            (48...57).contains($0) || $0 == 32 || $0 == 44 || $0 == 45
        }
    }

    private func receive() throws {
        var synced = false, buffer: [UInt8] = []
        var pending = 0
        while true {
            let block = output.fileHandleForReading.availableData
            if block.isEmpty { break }
            buffer.append(contentsOf: block)
            var pos = 0
            while pos < buffer.count {
                if pending > 0 {
                    guard buffer.count - pos >= pending else { break }
                    let frame = try decode(buffer[pos..<(pos + pending)])
                    pos += pending
                    pending = 0
                    DispatchQueue.main.async {
                        if !self.stopped { self.onFrame?(frame) }
                    }
                    continue
                }
                guard let end = buffer[pos...].firstIndex(of: 10) else {
                    if buffer.count - pos > 8192 { throw WireError.unexpectedOutput }
                    break
                }
                let line = String(decoding: buffer[pos..<end], as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                pos = end + 1
                if !synced {
                    if line.hasSuffix("FOLIO/1") {
                        synced = true
                        DispatchQueue.main.async { self.handshake() }
                    } else {
                        record(Data((line + "\n").utf8))
                    }
                } else if line.hasPrefix("S ") {
                    let state = String(line.dropFirst(2))
                    if validState(state) { UserDefaults.standard.set(state, forKey: preference) }
                } else if line.hasPrefix("P "), let n = Int(line.dropFirst(2)),
                          n > 0, n <= width * height * 2 {
                    pending = n
                } else if !line.isEmpty {
                    record(Data((line + "\n").utf8))
                }
            }
            if pos > 0 { buffer.removeFirst(pos) }
        }
    }

    private func handshake() {
        guard !stopped else { return }
        ready = true
        if let payload = UserDefaults.standard.string(forKey: preference), validState(payload) {
            send("S " + payload)
        }
        reportTime()
        let nextMinute = (floor(Date().timeIntervalSince1970 / 60) + 1) * 60
        let timer = Timer(fire: Date(timeIntervalSince1970: nextMinute), interval: 60, repeats: true) {
            [weak self] _ in self?.reportTime()
        }
        clock = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func reportTime() {
        let now = Date()
        send("D \(Int(now.timeIntervalSince1970) + TimeZone.autoupdatingCurrent.secondsFromGMT(for: now))")
    }

    func send(_ line: String) {
        guard ready, !stopped, process.isRunning else { return }
        do {
            try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
        } catch {
            fail("The emulator stopped accepting input.")
        }
    }

    private func fail(_ reason: String) {
        guard !stopped else { return }
        stop()
        errors.lock()
        let message = String(decoding: log, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        errors.unlock()
        onFailure?(message.isEmpty ? reason : reason + "\n\n" + message.suffix(900))
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        clock?.invalidate()
        if process.isRunning { process.terminate() }
        try? input.fileHandleForWriting.close()
    }
}

private final class ReaderView: NSView {
    var frameImage: CGImage? { didSet { needsDisplay = true } }
    var send: ((String) -> Void)?
    private var origin: NSPoint?
    private var scrollDistance: CGFloat = 0
    private var turned = false
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    private var scale: CGFloat { min(bounds.width / shellSize.width, bounds.height / shellSize.height) }
    private var panel: NSRect {
        let w = CGFloat(width) * scale, h = CGFloat(height) * scale
        return backingAlignedRect(NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2,
                                         width: w, height: h), options: .alignAllEdgesNearest)
    }

    override func draw(_ dirtyRect: NSRect) {
        charcoal.setFill()
        bounds.fill()
        let rect = panel
        let radius = max(3, scale * 12)
        let edge = NSBezierPath(roundedRect: rect.insetBy(dx: -1.5, dy: -1.5),
                                xRadius: radius + 1.5, yRadius: radius + 1.5)
        NSColor.black.setFill()
        edge.fill()
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
        guard let image = frameImage else {
            ivory.setFill()
            rect.fill()
            label("Folio", at: NSPoint(x: rect.midX, y: rect.midY + scale * 40),
                  font: serif(140 * scale), color: ink)
            label("Starting Linux…", at: NSPoint(x: rect.midX, y: rect.midY - scale * 88),
                  font: .systemFont(ofSize: 32 * scale, weight: .medium), color: ink)
            return
        }
        if let context = NSGraphicsContext.current?.cgContext {
            context.interpolationQuality = .high
            context.draw(image, in: rect)
        }
    }

    private func screenPoint(_ event: NSEvent) -> NSPoint {
        let local = convert(event.locationInWindow, from: nil)
        let rect = panel
        return NSPoint(x: (local.x - rect.minX) / rect.width * CGFloat(width),
                       y: (rect.maxY - local.y) / rect.height * CGFloat(height))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        origin = panel.contains(convert(event.locationInWindow, from: nil)) ? screenPoint(event) : nil
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = origin else { return }
        origin = nil
        let end = screenPoint(event)
        let dx = end.x - start.x, dy = end.y - start.y
        if abs(dx) > 120 && abs(dx) > abs(dy) {
            send?(dx < 0 ? "K next" : "K prev")
        } else if abs(dx) < 70, abs(dy) < 70 {
            let x = min(width - 1, max(0, Int(start.x)))
            let y = min(height - 1, max(0, Int(start.y)))
            send?("T \(x) \(y)")
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { scrollDistance = 0; turned = false }
        guard !turned, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return }
        scrollDistance += event.scrollingDeltaX
        if abs(scrollDistance) > 75 {
            send?(scrollDistance < 0 ? "K next" : "K prev")
            turned = true
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            if event.charactersIgnoringModifiers == "+" { send?("K bigger"); return }
            super.keyDown(with: event)
            return
        }
        guard event.modifierFlags.intersection([.control, .option]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 124, 121: send?("K next")
        case 123, 116: send?("K prev")
        case 53: send?("K back")
        case 36, 76: send?("K enter")
        case 51, 117: send?("K delete")
        default:
            if let text = event.characters, text.utf8.count == 1,
               let value = text.utf8.first, (32...126).contains(value) {
                send?("C \(value)")
            } else { super.keyDown(with: event) }
        }
    }
}

private final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let display = SerialDisplay()
    private var window: NSWindow!
    private let reader = ReaderView()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.url(forResource: "Folio", withExtension: "icns") == nil {
            NSApp.applicationIconImage = dockIcon()
        }
        installMenus()
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1100, height: 800)
        let scale = min(0.5, (visible.height - 62) / shellSize.height, (visible.width - 40) / shellSize.width)
        let rect = NSRect(origin: .zero, size: NSSize(width: shellSize.width * scale, height: shellSize.height * scale))
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.title = "Folio"
        window.backgroundColor = charcoal
        window.contentAspectRatio = shellSize
        window.contentMinSize = NSSize(width: shellSize.width / 4, height: shellSize.height / 4)
        window.delegate = self
        window.contentView = reader
        window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                      y: visible.midY - window.frame.height / 2))
        reader.setAccessibilityLabel("Folio reader")
        reader.send = { [weak self] in self?.display.send($0) }
        display.onFrame = { [weak self] in self?.reader.frameImage = $0 }
        display.onFailure = { [weak self] in self?.showError($0) }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(reader)
        NSApp.activate(ignoringOtherApps: true)
        do { try display.start() } catch { showError(error.localizedDescription) }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Folio couldn't keep the emulator running"
        alert.informativeText = message
        alert.addButton(withTitle: "Close")
        alert.beginSheetModal(for: window) { [weak self] _ in self?.window.close() }
    }

    @objc private func action(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { display.send("K " + name) }
    }

    private func installMenus() {
        let main = NSMenu()
        func add(_ name: String) -> NSMenu {
            let menu = NSMenu(title: name)
            main.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = menu
            return menu
        }
        let appMenu = add("Folio")
        appMenu.addItem(withTitle: "About Folio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Folio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Folio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let menu = add("Reader")
        for (title, key, event) in [("Home","1","home"), ("Library","2","library"), ("Bookmarks","3","marks"),
                                    ("Settings","4","settings"), ("Toggle Bookmark","b","bookmark"),
                                    ("Larger Text","=","bigger"), ("Smaller Text","-","smaller")] {
            if event == "bookmark" || event == "bigger" { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle: title, action: #selector(action(_:)), keyEquivalent: key)
            item.representedObject = event
            item.target = self
        }
        let windowMenu = add("Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = main
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowWillClose(_ notification: Notification) { display.stop() }
    func applicationWillTerminate(_ notification: Notification) { display.stop() }
}

signal(SIGPIPE, SIG_IGN)
let application = NSApplication.shared
private let delegate = App()
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()
