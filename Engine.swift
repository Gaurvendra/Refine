import AppKit
import ApplicationServices

enum WritingModel: String, CaseIterable {
    case small = "0.6B", medium = "1.7B", large = "4B"
    var detail: String {
        switch self {
        case .small: return "Quick edits"
        case .medium: return "Everyday writing"
        case .large: return "Longer rewrites"
        }
    }
    var weight: String { self == .small ? "639 MB" : self == .medium ? "1.83 GB" : "4.28 GB" }
    var file: String { "Qwen3-\(rawValue)-Q8_0.gguf" }
}
struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
struct Job {
    let text: String, mode: String, dialect: String, size: WritingModel, cpu: Bool
    func execute() throws -> String {
        let task = Process(), input = Pipe(), output = Pipe()
        let bundle = Bundle.main
        guard let worker = bundle.url(forAuxiliaryExecutable: "refine-worker"),
              let file = bundle.url(forResource: size.file, withExtension: nil)
        else { throw Failure("Missing engine or weights. Run the installer again.") }
        task.executableURL = worker
        task.arguments = [file.path, mode, dialect, cpu ? "cpu" : "metal"]
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 120, execute: timeout)
        defer { timeout.cancel() }
        try input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        if task.terminationStatus == 3 { throw Failure("Try a shorter passage without special model markers.") }
        guard task.terminationStatus == 0, let value = String(data: data, encoding: .utf8)
        else { throw Failure("Incomplete result. Try a shorter passage, CPU only or a smaller model.") }
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("<think>"), !clean.contains("</think>"), !clean.contains("<|")
        else { throw Failure("Unexpected response. Original kept. Try another model.") }
        return String(text.prefix(while: { $0.isWhitespace })) + clean +
            String(text.reversed().prefix(while: { $0.isWhitespace }).reversed())
    }
}

private func attr(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
    var obj: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, key as CFString, &obj) == .success else { return nil }
    return obj
}
struct Selection {
    let app: NSRunningApplication
    let field: AXUIElement
    let text: String
    let range: CFRange
    static func read() -> Selection? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let raw = attr(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        let field = raw as! AXUIElement
        guard attr(field, kAXSubroleAttribute) as? String != "AXSecureTextField",
              let text = attr(field, kAXSelectedTextAttribute) as? String, !text.isEmpty,
              let value = attr(field, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.length > 0 else { return nil }
        return Selection(app: app, field: field, text: text, range: range)
    }
    func replace(_ result: String) -> Bool {
        guard let current = Self.read(), app.processIdentifier == current.app.processIdentifier,
              CFEqual(field, current.field), current.text == text,
              current.range.location == range.location, current.range.length == range.length else { return false }
        return AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, result as CFString) == .success
    }
}

func eligibleForDirectEdit(_ source: String, _ result: String) -> Bool {
    guard source.count > 4, result.count <= source.count * 3 / 2 + 4,
          result.count * 4 >= source.count * 3,
          source.filter({ $0.isNumber }) == result.filter({ $0.isNumber }),
          source.filter({ $0.isNewline }) == result.filter({ $0.isNewline }) else { return false }
    for marker in ["@","http","/","_","{","}","=","\u{60}","<",">",":","$"] {
        if source.contains(marker) || result.contains(marker) { return false }
    }
    return true
}
