import SwiftUI
import ApplicationServices

struct RefineSettings: View {
    @ObservedObject var owner: Refine
    @State private var advanced = false
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) var scheme
    var ink: Color { scheme == .dark ? .mint : Color(red:0.02,green:0.40,blue:0.39) }
    let card = Color(nsColor:.controlBackgroundColor)
    var body: some View {
        VStack(spacing:0) {
            header
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    if !owner.trusted && owner.showSetup { permission }
                    HStack {
                        Text("Writing model").font(.title3.bold())
                        Spacer()
                        Label(owner.cpu ? "CPU only" : "Automatic · Metal",systemImage:"memorychip").foregroundStyle(.secondary)
                    }
                    HStack(spacing:12) {
                        ForEach(WritingModel.allCases,id:\.self) { size in modelCard(size) }
                    }.disabled(owner.working)
                    HStack {
                        Text("Writing style").font(.headline)
                        Spacer()
                        Picker("Style",selection:$owner.mode) {
                            ForEach(["Grammar","Professional","Concise","Casual"],id:\.self) { Text($0) }
                        }.labelsHidden().pickerStyle(.segmented).frame(width:397)
                    }.disabled(owner.working)
                    editor
                    if owner.trusted && !owner.keyOK { Text("Shortcut unavailable. Choose another in Advanced.").foregroundStyle(.orange) }
                }.padding(.horizontal,24).padding(.vertical,16)
            }
            Divider()
            HStack(spacing:12) {
                Button { advanced = true } label: { Label("Advanced",systemImage:"slider.horizontal.3") }.disabled(owner.working)
                if owner.murmur {
                    Button(owner.listening ? "Cancel dictation" : "Dictate with Murmur") {
                        if owner.listening { owner.stopHandoff(); owner.status = "Handoff cancelled." }
                        else { owner.handoff() }
                    }.disabled(owner.working)
                }
                Spacer()
                Text("Saved automatically").font(.caption).foregroundStyle(.secondary).help("Preferences only")
                Button("Done") { owner.stopHandoff(); owner.window.close() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal,24).padding(.vertical,15)
        }.frame(width:700,height:660).background(Color(nsColor:.windowBackgroundColor))
        .tint(ink).sheet(isPresented:$advanced) { options }
        .onChange(of:owner.focusRequest) { _,_ in focused = true }
    }
    var header: some View {
        HStack(spacing:15) {
            Image(systemName:"pencil.line").font(.system(size:31,weight:.medium)).foregroundStyle(.mint)
                .frame(width:54,height:54).background(.mint.opacity(0.13),in:RoundedRectangle(cornerRadius:15))
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:10) {
                    Text("Refine").font(.system(size:26,weight:.bold,design:.rounded))
                    Label("Offline",systemImage:"lock.fill").font(.caption.weight(.medium)).foregroundStyle(.mint)
                }
                Text(owner.trusted && owner.keyOK ? "Select text and press ⌥⌘\(owner.key) to refine it." : "Paste a draft, then press ⌘Return to refine it.")
                    .foregroundStyle(.white.opacity(0.82))
            }
            Spacer()
            HStack(spacing:7) {
                Circle().fill(owner.awaitingAccess ? Color.orange : .mint).frame(width:8,height:8)
                Text(owner.working ? "Refining…" : owner.trusted && owner.keyOK ? "Ready to refine" : "Editor ready")
                    .font(.callout.weight(.medium))
            }.padding(.horizontal,13).padding(.vertical,8).background(.white.opacity(0.1),in:Capsule())
        }.foregroundStyle(.white).padding(24)
        .background(LinearGradient(colors:[Color(red:0.06,green:0.10,blue:0.17),Color(red:0.06,green:0.23,blue:0.25)],startPoint:.leading,endPoint:.trailing))
    }
    var permission: some View {
        HStack(alignment:.top,spacing:14) {
            Image(systemName:"keyboard").font(.title2).foregroundStyle(ink)
            VStack(alignment:.leading,spacing:8) {
                Text(owner.awaitingAccess ? "Turn on Refine in Accessibility" : "Edit selected text in other apps")
                    .font(.headline)
                Text(owner.awaitingAccess
                    ? "Open System Settings → Privacy & Security → Accessibility. Turn on Refine. If it’s missing, click + and choose the installed Refine app. This window updates automatically."
                    : "Press ⌥⌘\(owner.key) to check a selection. Refine uses Accessibility to read and replace selected text on your Mac. You can also paste text here without granting access.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:12) {
                    Button(owner.awaitingAccess ? "Open System Settings" : "Enable shortcut") {
                        owner.requestAccess()
                    }.buttonStyle(.borderedProminent)
                    Button("Use editor only") { owner.useEditorOnly() }
                }
            }
            Spacer(minLength:0)
        }.padding(14).background(card,in:RoundedRectangle(cornerRadius:13))
    }
    func modelCard(_ model:WritingModel) -> some View {
        let selected = model == owner.size
        return Button { owner.size = model } label: {
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Image(systemName:model == .small ? "bolt" : model == .medium ? "text.alignleft" : "square.and.pencil")
                        .font(.system(size:19,weight:.medium)).foregroundStyle(ink)
                    Spacer()
                    Image(systemName:selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? ink : Color.secondary.opacity(0.5)).font(.title3)
                }.padding(.bottom,5)
                Text("Qwen3 \(model.rawValue)").font(.system(size:17,weight:.semibold))
                Text(model.detail).foregroundStyle(.secondary)
                Text("Q8_0   ·   \(model.weight)").font(.system(size:11,weight:.medium,design:.monospaced)).foregroundStyle(ink).padding(.top,4)
            }.padding(15).frame(maxWidth:.infinity,alignment:.leading)
                .background(card).overlay(selected ? ink.opacity(0.07) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius:13))
                .overlay(RoundedRectangle(cornerRadius:13).stroke(selected ? ink : Color.secondary.opacity(0.2),lineWidth:selected ? 2 : 1))
        }.buttonStyle(.plain)
    }
    var editor: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(alignment:.top,spacing:12) {
                VStack(alignment:.leading) {
                    Text(owner.listening ? "Murmur input" : "Original").font(.headline)
                    TextEditor(text:Binding(get:{owner.source},set:{owner.edited($0)})).focused($focused)
                        .disabled(owner.working).accessibilityLabel("Original draft")
                }
                Divider()
                VStack(alignment:.leading) {
                    Text("Suggestion").font(.headline).foregroundStyle(ink)
                    ScrollView {
                        Text(owner.output.isEmpty ? "Your revision will appear here." : owner.output)
                            .foregroundStyle(owner.output.isEmpty ? Color.secondary : Color.primary)
                            .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }.font(.body).frame(height:108)
            Divider()
            HStack {
                Button("Clear") { owner.clear() }
                Button("Try example") { owner.edited("she dont know if the files has been sent yet.") }.disabled(!owner.source.isEmpty || owner.listening)
                Spacer()
                Button("Copy") { owner.copy(owner.output) }.disabled(owner.output.isEmpty)
                if owner.selection != nil {
                    Button("Replace") { owner.apply() }.disabled(owner.output.isEmpty || owner.output == owner.source)
                }
                Button("Refine") { owner.run() }.buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return,modifiers:.command).disabled(owner.source.isEmpty)
            }.disabled(owner.working)
            Text(owner.status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(14).background(card,in:RoundedRectangle(cornerRadius:13))
    }
    var options: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("Advanced").font(.title2.bold())
            HStack {
                Label(owner.trusted ? "Accessibility enabled" : "Editor only",systemImage:owner.trusted ? "checkmark.circle" : "keyboard")
                    .foregroundStyle(ink)
                Spacer()
                if !owner.trusted {
                    Button("Enable shortcut…") {
                        advanced = false
                        DispatchQueue.main.async { owner.requestAccess() }
                    }
                }
            }
            Picker("Selection shortcut",selection:$owner.key) {
                ForEach(["R","E","J"],id:\.self) { Text("⌥⌘"+$0).tag($0) }
            }.onChange(of:owner.key) { _,_ in owner.register() }
            Picker("English spelling",selection:$owner.dialect) {
                ForEach(["Original","US","UK"],id:\.self) { Text($0) }
            }.pickerStyle(.segmented)
            Toggle("Use CPU only",isOn:$owner.cpu)
            Divider()
            Toggle("Replace simple grammar edits immediately",isOn:$owner.direct)
            Text("Selected text may change without review. For important writing, leave this off. Recover your previous text with Copy Original.").foregroundStyle(.secondary)
            Toggle("Enable Murmur handoff",isOn:$owner.murmur)
                .onChange(of:owner.murmur) { _,_ in owner.stopHandoff(); owner.menu() }
            Text("Choose Dictate with Murmur and use Fn. Refine edits the next text entered in this window. You can also paste a transcript manually.").foregroundStyle(.secondary)
            Divider()
            HStack {
                Button("Restore defaults") {
                    owner.key = "R"; owner.dialect = "Original"; owner.mode = "Grammar"
                    owner.cpu = false; owner.direct = false; owner.size = .medium; owner.murmur = false
                }
                Spacer()
                Button("Done") { advanced = false }.keyboardShortcut(.defaultAction)
            }
        }.frame(width:420).padding(24)
    }
}
