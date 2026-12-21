import SwiftUI
import Carbon
import ApplicationServices
import Darwin

signal(SIGPIPE, SIG_IGN)

final class Refine: NSObject, NSApplicationDelegate, ObservableObject {
    @Published var source = ""
    @Published var output = ""
    @Published var status = "Type or paste a draft to try Refine."
    @Published var working = false
    @Published var trusted = AXIsProcessTrusted()
    @Published var showSetup = false
    @Published var awaitingAccess = false
    private let testing = CommandLine.arguments.contains("--ui-test")
    private let setupFlag = "completedAccessibilitySetup"
    private var requestedThisSession = false
    @Published var selection: Selection?
    @Published var listening = false
    @Published var focusRequest = 0
    @Published var keyOK = false
    let size = WritingModel.medium
    @Published var mode = "Grammar" { didSet {
        output = ""
        status = mode == "Grammar" ? "Check English grammar with GECToR." : "Qwen will rewrite your text locally. Review changes carefully."
        prepareModel()
    } }
    @Published var dialect = UserDefaults.standard.string(forKey:"dialect") ?? "Original" { didSet { UserDefaults.standard.set(dialect,forKey:"dialect"); prepareModel() } }
    @Published var cpu = UserDefaults.standard.bool(forKey:"cpu") { didSet { UserDefaults.standard.set(cpu,forKey:"cpu"); prepareModel() } }
    @Published var direct = UserDefaults.standard.bool(forKey:"direct") { didSet { UserDefaults.standard.set(direct,forKey:"direct") } }
    @Published var murmur = UserDefaults.standard.bool(forKey:"murmur") { didSet { UserDefaults.standard.set(murmur,forKey:"murmur") } }
    @Published var key = UserDefaults.standard.string(forKey:"key") ?? "R" { didSet { UserDefaults.standard.set(key,forKey:"key") } }
    private var preparation: DispatchWorkItem?
    private func prepareModel() {
        guard !testing else { return }
        preparation?.cancel()
        guard mode=="Grammar" else {return}
        let job=Job(text:"",mode:mode,dialect:dialect,size:size,cpu:cpu)
        let prepare=DispatchWorkItem { EditorEngine.shared.prepare(job) }
        preparation=prepare
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15,execute:prepare)
    }
    var window: NSWindow!
    var item: NSStatusItem!
    var hotkey: EventHotKeyRef?
    var last = ""
    var original = ""
    var timer: Timer?
    var pending: DispatchWorkItem?
    func applicationDidFinishLaunching(_ notification: Notification) {
        if !testing {
            if trusted {
                UserDefaults.standard.set(true, forKey: setupFlag)
            } else {
                showSetup = !UserDefaults.standard.bool(forKey: setupFlag)
            }
        }
        let main = NSMenu()
        let rootItem = NSMenuItem()
        main.addItem(rootItem)
        let appMenu = NSMenu(title:"Refine")
        rootItem.submenu = appMenu
        appMenu.addItem(withTitle:"Quit Refine",action:#selector(quit),keyEquivalent:"q").target = self
        let edit = NSMenu(title:"Edit")
        let parent = NSMenuItem()
        main.addItem(parent); parent.submenu = edit
        for (title,action,key) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle:title,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        NSApp.mainMenu = main
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName:"pencil.line", accessibilityDescription:"Refine")
        item.button?.toolTip = "Refine"
        window = NSWindow(contentRect: NSRect(x:0,y:0,width:700,height:660),
                          styleMask:[.titled,.closable,.miniaturizable], backing:.buffered, defer:false)
        window.title = "Refine"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentView = NSHostingView(rootView: RefineSettings(owner:self))
        window.center()
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { (NSApp.delegate as? Refine)?.capture() }
            return noErr
        }, 1, &spec, nil, nil)
        register()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats:true) { [weak self] _ in
            guard let self else { return }
            self.refreshAccess()
            if !self.window.isVisible && self.listening { self.stopHandoff() }
        }
        show()
        prepareModel()
        if testing {
            DispatchQueue.main.asyncAfter(deadline:.now()+1.0) {
                guard !self.showSetup, !self.awaitingAccess,
                      self.window.isVisible, self.window.contentView != nil,
                      self.item.menu?.item(withTitle:"Settings…") != nil else {
                    print("FAIL: editor window or menu missing")
                    exit(3)
                }
                self.edited("Temporary draft")
                guard self.source == "Temporary draft" && self.output.isEmpty else { exit(4) }
                self.clear()
                guard self.source.isEmpty && self.output.isEmpty else { exit(5) }
                print("PASS: window, menu and editor state")
                exit(0)
            }
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        if item != nil && window != nil { refreshAccess() }
    }
    func refreshAccess() {
        guard !testing else { return }
        let allowed = AXIsProcessTrusted()
        guard allowed != trusted else { return }
        trusted = allowed
        register()
        selection = nil
        if allowed {
            let returnToEditor = awaitingAccess && window.isVisible
            UserDefaults.standard.set(true, forKey: setupFlag)
            showSetup = false
            awaitingAccess = false
            if !working && !listening {
                status = keyOK ? "Shortcut enabled. Select text in another app and press ⌥⌘\(key)." :
                    "Accessibility enabled. Choose a different shortcut in Advanced."
            }
            if returnToEditor { show() }
        } else {
            awaitingAccess = false
            if !working && !listening {
                status = "Accessibility is off. Paste a draft here or re-enable access in Advanced."
            }
        }
    }
    func useEditorOnly() {
        UserDefaults.standard.set(true, forKey: setupFlag)
        showSetup = false
        awaitingAccess = false
        status = "Type or paste a draft. You can enable the shortcut later in Advanced."
        focusRequest += 1
    }
    @objc func requestAccess() {
        guard !testing else { return }
        show()
        refreshAccess()
        guard !trusted else { return }
        showSetup = true
        awaitingAccess = true
        if !requestedThisSession {
            requestedThisSession = true
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        } else if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    func menu() {
        let m = NSMenu()
        func add(_ title:String,_ sel:Selector) {
            m.addItem(withTitle:title, action:sel, keyEquivalent:"").target = self
        }
        add("Settings…",#selector(show))
        if !trusted { add("Enable Selection Shortcut…",#selector(requestAccess)) }
        if murmur { add("Dictate with Murmur…",#selector(handoff)) }
        add("Copy Last Result",#selector(copyLast))
        add("Copy Original",#selector(copyOriginal))
        add("Clear Text",#selector(clear))
        m.addItem(.separator())
        add("Quit Refine",#selector(quit))
        item.menu = m
    }
    func register() {
        if let h = hotkey { UnregisterEventHotKey(h); hotkey = nil }
        guard trusted && !testing else { keyOK = false; menu(); return }
        let code = key == "R" ? kVK_ANSI_R : key == "E" ? kVK_ANSI_E : kVK_ANSI_J
        keyOK = RegisterEventHotKey(UInt32(code), UInt32(cmdKey | optionKey),
            EventHotKeyID(signature:0x52464E45,id:1), GetApplicationEventTarget(),0,&hotkey) == noErr
        menu()
    }
    @objc func show() {
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        show(); return true
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func clear() {
        guard !working else { return }
        stopHandoff()
        source = ""; output = ""; last = ""; original = ""; selection = nil
        status = "Ready for a new draft."
    }
    func copy(_ value:String) {
        guard !value.isEmpty else { NSSound.beep(); return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(value, forType:.string)
        status = "Copied to the clipboard."
    }
    @objc func copyLast() { copy(last) }
    @objc func copyOriginal() { copy(original) }
    func stopHandoff() {
        listening = false
        pending?.cancel(); pending = nil
    }
    @objc func handoff() {
        guard murmur, !working else { return }
        show()
        guard source.isEmpty else { status = "Clear your current draft before dictating."; return }
        let id = "local.murmur.dictation"
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) else {
            status = "Murmur not found. You can still type or paste here."; return
        }
        if NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            NSWorkspace.shared.openApplication(at:url,configuration:config) { _, error in
                DispatchQueue.main.async {
                    if error != nil { self.status = "Open Murmur manually, then try again."; self.stopHandoff() }
                    else if self.listening { self.show(); self.focusRequest += 1 }
                }
            }
        }
        listening = true; focusRequest += 1
        status = "Hold Fn and speak. The next draft entered here will be refined automatically."
    }
    func edited(_ text:String) {
        source = text; selection = nil; output = ""
        pending?.cancel()
        if listening && murmur && !text.isEmpty {
            let action = DispatchWorkItem { [weak self] in
                guard let self, self.listening, self.murmur, self.window.isVisible, self.source == text else {return}
                self.run()
            }
            pending = action
            DispatchQueue.main.asyncAfter(deadline:.now()+0.8, execute:action)
        }
    }
    func capture() {
        guard !working else { show(); return }
        stopHandoff()
        guard let value = Selection.read() else {
            show(); status = "Select editable text in another app, or paste your draft below."; return
        }
        if window.isVisible && !source.isEmpty && source != original && source != value.text {
            show(); status = "Clear the open draft before capturing a new selection."; return
        }
        selection = value; source = value.text
        run()
    }
    func run() {
        guard !working else { return }
        stopHandoff()
        output = ""
        guard source.utf8.count <= 12000, !source.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            status = "Enter 1–12,000 bytes of text. Split long drafts."; show(); return
        }
        let job = Job(text:source,mode:mode,dialect:dialect,size:size,cpu:cpu)
        let instant = direct && selection != nil && mode == "Grammar"
        preparation?.cancel()
        let started = ProcessInfo.processInfo.systemUptime
        working = true; status = "Editing on this Mac…"
        item.button?.title = "…"
        if !instant { show() }
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try job.execute() }
            DispatchQueue.main.async {
                self.working = false; self.item.button?.title = ""
                switch result {
                case .failure(let error): self.status = error.localizedDescription
                case .success(let text):
                    self.output = text; self.last = text; self.original = job.text
                    self.status = text == job.text ? "No changes suggested." : "Review the suggestion before using it."
                    self.status += String(format:"  ·  %.2f s",ProcessInfo.processInfo.systemUptime-started)
                    if instant && text != job.text && eligibleForDirectEdit(job.text,text),
                       self.selection?.replace(text) == true {
                        self.selection = nil; self.status = "Replaced selection. Copy Original is in the menu."; return
                    }
                }
                self.show()
            }
        }
    }
    func apply() {
        guard let target = selection, !output.isEmpty, !working else { return }
        let result = output
        working = true
        window.orderOut(nil)
        target.app.activate(options:[])
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35) {
            self.working = false
            if target.replace(result) { self.selection = nil; self.status = "Selection replaced." }
            else { self.status = "Selection changed or unavailable. Use Copy to paste manually."; self.show() }
        }
    }
}
if CommandLine.arguments.contains("--self-test") {
    guard !eligibleForDirectEdit("Pay 20 today","Pay 30 today"),
          !eligibleForDirectEdit("hello@example.com","hello@example.com"),
          eligibleForDirectEdit("she dont know","She doesn’t know.") else { exit(2) }
    do {
        func check(_ input:String) throws -> String {
            try Job(text:input,mode:"Grammar",dialect:"Original",size:.medium,cpu:true).execute()
        }
        let sample="She are happy."
        let start=ProcessInfo.processInfo.systemUptime
        let answer=try check(sample)
        let cold=ProcessInfo.processInfo.systemUptime-start
        var timings=[Double]()
        for _ in 0..<11 {
            let mark=ProcessInfo.processInfo.systemUptime
            guard try check(sample)==answer else {exit(7)}
            timings.append(ProcessInfo.processInfo.systemUptime-mark)
        }
        print(String(format:"BENCHMARK GECToR cold %.3fs warm median %.3fs",cold,timings.sorted()[5]))
        var good=0
        for (draft,target) in [(sample,"She is happy."),("He go to school every day.","He goes to school every day."),("I has a cat.","I have a cat."),("They is late.","They are late.")] {
            let suggestion=try check(draft)
            print("CHECK",draft,"→",suggestion)
            if suggestion==target { good+=1 }
        }
        let protected="  foo_bar = 23\n\nwww.example.com\r\n"
        guard good==4, try check("They were late.")=="They were late.", try check(protected)==protected, try check("I went to the store yesterday.")=="I went to the store yesterday." else {exit(8)}
        print("PASS grammar and protected text")
        if CommandLine.arguments.contains("--rewrite") {
            let draft="hey can u send me the report today please?"
            let rewrite=try Job(text:draft,mode:"Professional",dialect:"Original",size:.medium,cpu:true).execute()
            print("CHECK Professional",rewrite)
            guard rewrite != draft, rewrite.lowercased().contains("report"), try check(sample)==answer else {exit(9)}
            print("PASS offline rewrite and return to grammar")
        }
    } catch { print("FAIL",error.localizedDescription); exit(1) }
    exit(0)
}
let app = NSApplication.shared
let delegate = Refine()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
