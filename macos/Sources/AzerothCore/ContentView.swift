import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(LauncherModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Binding var choosing: Bool
    private let hero = Art.image("hero", maxPixel: 1600)
    private let logo = Art.image("logo", maxPixel: 600)

    var body: some View {
        @Bindable var model = model
        ZStack {
            column.frame(maxWidth: .infinity, alignment: .trailing)
            corner.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(width: 1100, height: 632) // plus the hidden 28 pt title bar
        .background { background.ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        .tint(Wow.gold)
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

    /// The logo and the controls, stacked right of the figure as on the 3.3.5a login screen.
    private var column: some View {
        VStack(spacing: 24) {
            logoView
            if model.chosen { form } else { serverQuestion }
        }
        .frame(width: 320)
        .padding(.trailing, 80)
        .padding(.bottom, 24)
        .frame(maxHeight: .infinity)
    }

    /// Server switch, update and version, out of the way of the login fields.
    private var corner: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let update = model.update {
                Button(model.installing ? "Updating…" : "Update to \(update.latest)") { model.installUpdate() }
                    .buttonStyle(WowButton(size: 12)).disabled(model.installing).fixedSize()
            }
            if model.chosen {
                HStack(spacing: 8) {
                    Button("ChromieCraft") { model.chooseServer(chromiecraft: true) }
                        .buttonStyle(WowButton(size: 12, lit: model.useChromieCraft)).fixedSize()
                    Button("My own server") { model.chooseServer(chromiecraft: false) }
                        .buttonStyle(WowButton(size: 12, lit: !model.useChromieCraft)).fixedSize()
                }
                HStack(spacing: 6) {
                    Circle().fill(Color(nsColor: model.status.color)).frame(width: 8, height: 8)
                    caption(model.status.text)
                    if model.useChromieCraft {
                        Link("Create an account", destination: URL(string: "https://www.chromiecraft.com")!)
                            .font(.callout.weight(.semibold)).foregroundStyle(Wow.gold).shadow(color: .black, radius: 2).padding(.leading, 8)
                    }
                }
            }
            Text("Version \(model.version)").font(.caption).foregroundStyle(.white.opacity(0.7))
                .shadow(color: .black, radius: 3)
        }
        .padding(22)
    }

    /// First run: ask how the player is going to play.
    private var serverQuestion: some View {
        VStack(spacing: 8) {
            Spacer()
            heading("How are you going to play?")
            Button("ChromieCraft") { model.chooseServer(chromiecraft: true) }
                .buttonStyle(WowButton(size: 20)).padding(.top, 10)
            caption("Their public servers. You need a ChromieCraft account.")
            Button("My own server") { model.chooseServer(chromiecraft: false) }
                .buttonStyle(WowButton(size: 20)).padding(.top, 14)
            caption("A server on this computer, or one you have the address for.")
            Spacer()
        }
        .multilineTextAlignment(.center)
    }

    private var form: some View {
        @Bindable var model = model
        return VStack(spacing: 16) {
            if !model.useChromieCraft {
                field("Server Address") {
                    TextField("", text: $model.realm, prompt: Text("127.0.0.1 or logon.example.com"))
                        .autocorrectionDisabled()
                        .onChange(of: model.realm) { model.ownAddressEdited() }
                }
            }
            field("Account Name") { TextField("", text: $model.account).autocorrectionDisabled() }
            field("Account Password") { SecureField("", text: $model.password) }
            Button("Play") { model.play() }
                .buttonStyle(WowButton(size: 22))
                .keyboardShortcut(.defaultAction).disabled(!model.canPlay)
                .padding(.horizontal, 50).padding(.top, 8)
            Toggle(isOn: $model.remember) { Text("Remember Account Name").font(Wow.font(13)).foregroundStyle(Wow.gold) }
                .toggleStyle(.checkbox)
                .onChange(of: model.remember) { model.rememberChanged() }
            if let busy = model.busy {
                HStack(spacing: 8) { ProgressView().controlSize(.small); caption(busy) }
            }
            if let error = model.error {
                // Takes its own height, so the logo gives up room rather than the message.
                Text(error).font(.callout).foregroundStyle(Color(red: 1, green: 0.5, blue: 0.45))
                    .shadow(color: .black, radius: 2).textSelection(.enabled)
                    .lineLimit(4).fixedSize(horizontal: false, vertical: true).help(error)
            }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    caption(model.wowPath.isEmpty ? "Wow.exe is not set" : model.wowPath)
                        .lineLimit(1).truncationMode(.head)
                    Button(model.wowPath.isEmpty ? "Browse…" : "Change") { choosing = true }
                        .buttonStyle(WowButton(size: 12)).fixedSize()
                }
                if model.wowPath.isEmpty {
                    Button("Get the game from ChromieCraft") { openURL(URL(string: "https://chromiecraft.com/en/downloads/")!) }
                        .buttonStyle(WowButton(size: 12, lit: false)).fixedSize()
                    caption("Unzip the download, then choose its Wow.exe.")
                }
                if model.wine.engine == nil {
                    Text(model.wine.help).font(.caption).foregroundStyle(.orange)
                        .shadow(color: .black, radius: 2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 12)
        }
        .multilineTextAlignment(.center)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Wow.font(20)).foregroundStyle(Wow.gold).shadow(color: .black, radius: 1, x: 1, y: 1)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.white).shadow(color: .black, radius: 2, x: 1, y: 1)
    }

    /// A gold label over a dark inset box with a metal edge.
    private func field(_ label: String, @ViewBuilder input: () -> some View) -> some View {
        VStack(spacing: 3) {
            Text(label).font(Wow.font(14)).foregroundStyle(Wow.gold).shadow(color: .black, radius: 1, x: 1, y: 1)
            input()
                .textFieldStyle(.plain).multilineTextAlignment(.center)
                .padding(.vertical, 7).padding(.horizontal, 10)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Wow.metal, lineWidth: 2))
        }
    }

    private var background: some View {
        Group {
            if let hero {
                Image(nsImage: hero).resizable().scaledToFill()
            } else {
                Rectangle().fill(.black)
            }
        }
        .frame(width: 1100, height: 660).clipped()
        .overlay { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .trailing) }
    }

    @ViewBuilder private var logoView: some View {
        if let logo { Image(nsImage: logo).resizable().scaledToFit().frame(maxHeight: 140) }
    }
}

private enum Wow {
    static let gold = Color(red: 1.0, green: 0.82, blue: 0.0)
    static let metal = LinearGradient(colors: [Color(white: 0.72), Color(red: 0.42, green: 0.36, blue: 0.24), Color(white: 0.22)],
                                      startPoint: .top, endPoint: .bottom)
    static func font(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .serif) }
}

/// Deep red plate, gold lettering, metal edge. `lit` false draws the unselected plate.
private struct WowButton: ButtonStyle {
    let size: CGFloat
    var lit = true

    func makeBody(configuration: Configuration) -> some View {
        Plate(configuration: configuration, size: size, lit: lit)
    }

    private struct Plate: View {
        let configuration: Configuration
        let size: CGFloat
        let lit: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 5)
            let colors = lit
                ? [Color(red: 0.66, green: 0.07, blue: 0.03), Color(red: 0.30, green: 0.01, blue: 0.0)]
                : [Color(white: 0.20), Color(white: 0.07)]
            configuration.label
                .font(Wow.font(size))
                .foregroundStyle(lit ? Wow.gold : Color(white: 0.75))
                .shadow(color: .black, radius: 1, x: 1, y: 1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, size * 0.45).padding(.horizontal, 12)
                .background(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom), in: shape)
                .overlay(shape.fill(.white.opacity(hover && enabled ? 0.1 : 0)))
                .overlay(shape.strokeBorder(Wow.metal, lineWidth: 2))
                .shadow(color: .black.opacity(0.6), radius: 4, y: 2)
                .saturation(enabled ? 1 : 0)
                .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.6)
                .contentShape(shape)
                .onHover { hover = $0 }
        }
    }
}
