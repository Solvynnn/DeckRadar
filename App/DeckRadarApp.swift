import AVFoundation
import ReplayKit
import SwiftUI

@main
struct DeckRadarApp: App {
    @StateObject private var radar = Radar()

    var body: some Scene {
        WindowGroup {
            MainView(radar: radar).onAppear { radar.start() }
        }
    }
}

struct MainView: View {
    @ObservedObject var radar: Radar

    var body: some View {
        NavigationStack {
            Form {
                Section("Окошко") {
                    PipPreview(layer: radar.pip.layer).frame(height: 230).listRowInsets(EdgeInsets())
                    Button("Открыть или закрыть окошко") { radar.pip.toggle() }
                }
                Section("1. Ключ игры") {
                    SecureField("Вставь ключ с developer.clashroyale.com", text: $radar.key)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("Проверить ключ") { radar.testKey() }
                }
                Section("2. Запись экрана") {
                    HStack {
                        Text("Нажми на кружок и выбери Deck Radar")
                        Spacer()
                        BroadcastButton().frame(width: 52, height: 52)
                    }
                    LabeledContent("Кадры", value: radar.gotFrames ? "идут" : "ещё нет")
                }
                Section("3. Заходи в игру") {
                    LabeledContent("Вижу", value: radar.seen)
                    Text(radar.status)
                }
            }
            .navigationTitle("Deck Radar")
        }
    }
}

struct PipPreview: UIViewRepresentable {
    let layer: AVSampleBufferDisplayLayer

    final class Holder: UIView {
        var video: CALayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            video?.frame = bounds
        }
    }

    func makeUIView(context: Context) -> Holder {
        let view = Holder()
        view.backgroundColor = .black
        view.video = layer
        view.layer.addSublayer(layer)
        return view
    }

    func updateUIView(_ view: Holder, context: Context) {}
}

struct BroadcastButton: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 52, height: 52))
        view.showsMicrophoneButton = false
        // ID берём из самого пакета: при установке через Sideloadly он меняется.
        if let folder = Bundle.main.builtInPlugInsURL,
           let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil),
           let plugin = files.first(where: { $0.pathExtension == "appex" }) {
            view.preferredExtension = Bundle(url: plugin)?.bundleIdentifier
        }
        return view
    }

    func updateUIView(_ view: RPSystemBroadcastPickerView, context: Context) {}
}
