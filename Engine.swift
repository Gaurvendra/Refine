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
private final class Worker {
    let process = Process()
    let input = Pipe(), output = Pipe()
    let size: WritingModel, cpu: Bool
    init(_ job: Job) throws {
        size=job.size; cpu=job.cpu
        guard let worker = Bundle.main.url(forAuxiliaryExecutable:"refine-worker"),
              let file = Bundle.main.url(forResource:size.file, withExtension:nil)
        else { throw Failure("Missing engine or weights. Reinstall Refine.") }
        process.executableURL=worker
        process.arguments=[file.path, cpu ? "cpu" : "metal"]
        process.standardInput=input
        process.standardOutput=output
        process.standardError=FileHandle.nullDevice
        try process.run()
    }
    func stop() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        try? output.fileHandleForReading.close()
    }
    func read(_ length:Int) throws -> Data {
        var result=Data()
        while result.count < length {
            guard let chunk=try output.fileHandleForReading.read(upToCount:length-result.count),
                  !chunk.isEmpty else { throw Failure("Local engine stopped. Try CPU only or a smaller model.") }
            result.append(chunk)
        }
        return result
    }
    func request(_ job: Job) throws -> String {
        guard job.text.utf8.count <= 12000,
              ["Grammar","Professional","Concise","Casual"].contains(job.mode),
              ["Original","UK","US"].contains(job.dialect) else { throw Failure("Check text length and settings.") }
        let timeout=DispatchWorkItem { [weak self] in
            if let self, self.process.isRunning { self.process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline:.now()+120,execute:timeout)
        defer { timeout.cancel() }
        var frame=Data("\(job.mode) \(job.dialect) \(job.text.utf8.count)\n".utf8)
        frame.append(contentsOf:job.text.utf8)
        try input.fileHandleForWriting.write(contentsOf:frame)
        let header=Array(try read(3))
        let data=try read(Int(header[1])*256+Int(header[2]))
        if header[0]==3 { throw Failure("Try a shorter passage without special model markers.") }
        guard header[0]==0, let answer=String(data:data,encoding:.utf8)
        else { throw Failure("Incomplete result. Try a shorter passage or a smaller model.") }
        return answer
    }
}

// Serialize model changes, preparation and edits off the UI thread.
final class EditorEngine {
    static let shared=EditorEngine()
    private let queue=DispatchQueue(label:"local.refine.inference",qos:.userInitiated)
    private var worker: Worker?
    private var expiration: DispatchWorkItem?
    private func releaseWorker() {
        expiration?.cancel(); expiration=nil
        worker?.stop(); worker=nil
    }
    func unload() { queue.async { self.releaseWorker() } }
    func prepare(_ job: Job) {
        queue.async { _ = try? self.send(job) }
    }
    func edit(_ job:Job) throws -> String { try queue.sync { try send(job) } }
    private func send(_ job:Job) throws -> String {
        expiration?.cancel()
        if worker?.size != job.size || worker?.cpu != job.cpu || worker?.process.isRunning != true {
            releaseWorker()
            worker=try Worker(job)
        }
        do {
            guard let current=worker else { throw Failure("Model unavailable.") }
            let result=try current.request(job)
            let expire=DispatchWorkItem { [weak self] in self?.releaseWorker() }
            expiration=expire
            queue.asyncAfter(deadline:.now()+300,execute:expire)
            return result
        } catch {
            releaseWorker()
            throw error
        }
    }
}

struct Job {
    let text: String, mode: String, dialect: String, size: WritingModel, cpu: Bool
    func execute() throws -> String {
        let value=try EditorEngine.shared.edit(self)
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
