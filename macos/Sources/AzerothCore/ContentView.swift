import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(LauncherModel.self) private var model
    @Binding var choosing: Bool
    private let hero = Art.image("hero", maxPixel: 1600)
    private let logo = Art.image("logo", maxPixel: 600)

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            artPanel
            if model.chosen { form } else { serverQuestion }
        }
        .frame(height: 560)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType(filenameExtension: "exe") ?? .data]) { result in
            if case .success(let url) = result { model.choose(url) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshWine() }
        .alert("AzerothCore is up to date", isPresented: $model.upToDateNotice) { Button("OK") {} } message: { Text("Version \(model.version)") }
        .alert("The update check failed", isPresented: $model.checkFailedNotice) { Button("OK") {} } message: { Text("GitHub did not answer. Check your connection, then try again.") }
        .task(id: model.realm) {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { await model.checkRealm() }
        }
    }

    /// First run: ask how the player is going to play.
    private var serverQuestion: some View {
        VStack(spacing: 10) {
            Text("How are you going to play?").font(.title2.bold())
            Button { model.chooseServer(chromiecraft: true) } label: { Text("ChromieCraft").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 12)
            Text("Their public servers. You need a ChromieCraft account.").font(.callout).foregroundStyle(.secondary)
            Button { model.chooseServer(chromiecraft: false) } label: { Text("My own server").frame(maxWidth: .infinity) }
                .controlSize(.large).padding(.top, 12)
            Text("A server on this computer, or one you have the address for.").font(.callout).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(width: 440)
    }

    private var form: some View {
        @Bindable var model = model
        return Form {
                if let update = model.update {
                    Section {
                        LabeledContent("Version \(update.latest) is available") {
                            Button(model.installing ? "Updating…" : "Update") { model.installUpdate() }.disabled(model.installing)
                        }
                    }
                }
                Section("Server") {
                    Picker("Play on", selection: Binding(get: { model.useChromieCraft }, set: { model.chooseServer(chromiecraft: $0) })) {
                        Text("ChromieCraft").tag(true)
                        Text("My own server").tag(false)
                    }
                    if model.useChromieCraft {
                        Link("Create a ChromieCraft account", destination: URL(string: "https://www.chromiecraft.com")!)
                    } else {
                        TextField("Address", text: $model.realm, prompt: Text("127.0.0.1 or logon.example.com"))
                            .autocorrectionDisabled()
                            .onChange(of: model.realm) { model.ownAddressEdited() }
                    }
                    LabeledContent("Status") {
                        Label(model.status.text, systemImage: "circle.fill")
                            .foregroundStyle(Color(nsColor: model.status.color))
                    }
                }
                Section("Account") {
                    TextField("Name", text: $model.account).autocorrectionDisabled()
                    SecureField("Password", text: $model.password)
                    Toggle("Remember me", isOn: $model.remember)
                        .onChange(of: model.remember) { model.rememberChanged() }
                }
                Section("Game") {
                    LabeledContent("Wow.exe") {
                        HStack {
                            Text(model.wowPath.isEmpty ? "Not set" : model.wowPath)
                                .lineLimit(1).truncationMode(.head).foregroundStyle(.secondary)
                            Button("Browse…") { choosing = true }
                        }
                    }
                    if let engine = model.wine.engine {
                        LabeledContent("Runs with", value: engine)
                    } else {
                        Label(model.wine.help, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Button { model.play() } label: { Text("Play").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                            .keyboardShortcut(.defaultAction).disabled(!model.canPlay)
                        if let busy = model.busy {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(busy).font(.callout).foregroundStyle(.secondary) }
                        }
                        if let error = model.error {
                            Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 440)
    }

    private var artPanel: some View {
        ZStack(alignment: .bottom) {
            if let hero {
                Image(nsImage: hero).resizable().scaledToFill().frame(width: 360, height: 560).clipped()
            } else {
                Rectangle().fill(.quaternary).frame(width: 360, height: 560)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            VStack(spacing: 6) {
                if let logo { Image(nsImage: logo).resizable().scaledToFit().frame(height: 72) }
                Text("Version \(model.version)").font(.caption).foregroundStyle(.white.opacity(0.75))
            }.padding(.bottom, 20)
        }
        .frame(width: 360, height: 560)
    }
}
