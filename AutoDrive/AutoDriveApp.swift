import SwiftUI
import MapKit
import AVFoundation
import Speech
import MediaPlayer
import Combine

@main
struct AutoDriveApp: App {
    @StateObject private var audio = AudioRouteManager()
    @StateObject private var voice = VoiceAssistant()
    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(audio)
                .environmentObject(voice)
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class AudioRouteManager: ObservableObject {
    @Published var route = "Ses çıkışı bekleniyor"
    @Published var active = false

    func activate() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP])
            try session.setActive(true)
            active = true
            refresh()
        } catch {
            route = "Ses başlatılamadı"
        }
    }

    func refresh() {
        route = AVAudioSession.sharedInstance().currentRoute.outputs
            .map { $0.portName }.joined(separator: ", ")
        if route.isEmpty { route = "Ses çıkışı bulunamadı" }
    }
}

@MainActor
final class VoiceAssistant: ObservableObject {
    @Published var listening = false
    @Published var transcript = "Komut vermek için mikrofona dokunun"
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "tr-TR"))

    func toggle() {
        if listening { stop(); return }
        Task {
            let speechOK = await withCheckedContinuation { c in
                SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
            }
            let micOK = await withCheckedContinuation { c in
                AVAudioApplication.requestRecordPermission { c.resume(returning: $0) }
            }
            guard speechOK, micOK, let recognizer, recognizer.isAvailable else {
                transcript = "Mikrofon ve konuşma tanıma izinlerini Ayarlar'dan açın."
                return
            }
            do { try begin(using: recognizer) }
            catch { transcript = "Mikrofon başlatılamadı: \(error.localizedDescription)" }
        }
    }

    private func begin(using recognizer: SFSpeechRecognizer) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement,
                                options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP])
        try session.setActive(true)
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            req.append(buffer)
        }
        engine.prepare()
        try engine.start()
        listening = true
        transcript = "Dinliyorum…"
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor in
                if let result { self?.transcript = result.bestTranscription.formattedString }
                if error != nil { self?.stop() }
            }
        }
    }

    func stop() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        listening = false
    }
}

@MainActor
final class MediaModel: ObservableObject {
    @Published var title = "Şu an çalan medya"
    @Published var artist = "Müzik uygulamasından başlatın"
    private let player = MPMusicPlayerController.systemMusicPlayer

    func refresh() {
        title = player.nowPlayingItem?.title ?? "Şu an çalan medya"
        artist = player.nowPlayingItem?.artist ?? "Müzik uygulamasından başlatın"
    }
    func playPause() {
        player.playbackState == .playing ? player.pause() : player.play()
        refresh()
    }
    func next() { player.skipToNextItem(); refresh() }
    func previous() { player.skipToPreviousItem(); refresh() }
}

struct MainView: View {
    @EnvironmentObject private var audio: AudioRouteManager
    @EnvironmentObject private var voice: VoiceAssistant
    @StateObject private var media = MediaModel()
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch tab {
                case 0: dashboard
                case 1: mapScreen
                case 2: assistant
                default: settings
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { audio.activate(); media.refresh() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("AUTODRIVE").font(.system(size: 13, weight: .bold)).tracking(3)
                Text(Date.now.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            Label(audio.active ? "AUDIO READY" : "AUDIO", systemImage: "waveform")
                .font(.system(size: 9, weight: .bold)).tracking(1)
                .padding(10).background(.white.opacity(0.08), in: Capsule())
        }
        .padding(.horizontal, 20).padding(.vertical, 15)
    }

    private var dashboard: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    metric("location.north.fill", "—", "YÖN")
                    metric("thermometer.medium", "—°", "SICAKLIK")
                    metric("wifi", "BAĞLI", "TELEFON")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Label("NAVİGASYON", systemImage: "location.fill")
                        .font(.system(size: 10, weight: .bold)).tracking(2)
                        .foregroundStyle(.white.opacity(0.5))
                    Text("Nereye\nsürüş yapalım?")
                        .font(.system(size: 27, weight: .semibold, design: .rounded))
                    Button { tab = 1 } label: {
                        Label("Haritayı aç", systemImage: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                    }.foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20).frame(height: 170)
                .background(LinearGradient(colors: [Color(white: 0.17), Color(white: 0.07)],
                                           startPoint: .topTrailing, endPoint: .bottomLeading),
                            in: RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 16) {
                    Label("MEDYA", systemImage: "waveform")
                        .font(.system(size: 10, weight: .bold)).tracking(2)
                        .foregroundStyle(.white.opacity(0.5))
                    HStack(spacing: 12) {
                        Image(systemName: "music.note")
                            .font(.system(size: 22)).frame(width: 52, height: 52)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(media.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(media.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                        }
                        Spacer()
                    }
                    HStack {
                        Spacer()
                        Button { media.previous() } label: { Image(systemName: "backward.end.fill") }
                        Spacer()
                        Button { media.playPause() } label: {
                            Image(systemName: "playpause.fill").font(.system(size: 19))
                                .foregroundStyle(.black).frame(width: 48, height: 42)
                                .background(.white, in: Capsule())
                        }
                        Spacer()
                        Button { media.next() } label: { Image(systemName: "forward.end.fill") }
                        Spacer()
                    }.buttonStyle(.plain).foregroundStyle(.white)
                }
                .padding(17).background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 20))
                HStack(spacing: 10) {
                    actionTile("phone.fill", "Telefon")
                    actionTile("message.fill", "Mesajlar")
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 18)
        }
    }

    private func metric(_ icon: String, _ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Image(systemName: icon).foregroundStyle(.white.opacity(0.45))
            Text(value).font(.system(size: 17, weight: .semibold))
            Text(label).font(.system(size: 8, weight: .bold)).tracking(1)
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private func actionTile(_ icon: String, _ title: String) -> some View {
        HStack {
            Image(systemName: icon)
            Text(title).font(.system(size: 12, weight: .semibold))
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 10))
        }
        .padding(15).frame(maxWidth: .infinity)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private var mapScreen: some View {
        Map { UserAnnotation() }
            .mapStyle(.standard(elevation: .realistic))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .padding(12)
    }

    private var assistant: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: voice.listening ? "waveform" : "mic.fill")
                .font(.system(size: 48, weight: .light))
                .frame(width: 150, height: 150)
                .background(.white.opacity(0.07), in: Circle())
            Text(voice.listening ? "DİNLİYORUM" : "SES ASİSTANI")
                .font(.system(size: 12, weight: .bold)).tracking(3)
            Text(voice.transcript).font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button { voice.toggle() } label: {
                Text(voice.listening ? "DİNLEMEYİ DURDUR" : "KONUŞMAYA BAŞLA")
                    .font(.system(size: 11, weight: .bold)).tracking(1.4)
                    .foregroundStyle(.black).padding(.horizontal, 25).padding(.vertical, 16)
                    .background(.white, in: Capsule())
            }
            Spacer()
            Text("Türkçe konuşma tanıma · iPhone mikrofonu")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("SİSTEM").font(.system(size: 11, weight: .bold)).tracking(2)
                .foregroundStyle(.white.opacity(0.45))
            Label("Ses: \(audio.route)", systemImage: "speaker.wave.2.fill")
            Label("Mikrofon: iPhone mikrofonu", systemImage: "mic.fill")
            Label("Arayüz: Premium Dark", systemImage: "circle.lefthalf.filled")
            Button("SES BAĞLANTISINI YENİLE") { audio.activate() }
                .font(.system(size: 11, weight: .bold)).padding()
                .foregroundStyle(.black).background(.white, in: Capsule())
            Text("AUX için uyumlu USB-C ses adaptörü gerekir. iOS aktif ses rotasını kendisi seçer.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.45))
            Spacer()
        }.padding(22)
    }

    private var footer: some View {
        HStack {
            tabButton("square.grid.2x2.fill", "ARAÇ", 0)
            tabButton("map.fill", "HARİTA", 1)
            tabButton("waveform", "ASİSTAN", 2)
            tabButton("slider.horizontal.3", "AYARLAR", 3)
        }
        .padding(.top, 12).padding(.bottom, 8)
        .background(Color(white: 0.045))
    }

    private func tabButton(_ icon: String, _ title: String, _ index: Int) -> some View {
        Button { tab = index } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 18))
                Text(title).font(.system(size: 9, weight: .bold)).tracking(1)
            }
            .foregroundStyle(tab == index ? .white : .white.opacity(0.35))
            .frame(maxWidth: .infinity)
        }.buttonStyle(.plain)
    }
}
