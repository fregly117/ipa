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
            AutoDriveRoot()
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
        } catch { route = "Ses başlatılamadı" }
    }

    func refresh() {
        route = AVAudioSession.sharedInstance().currentRoute.outputs
            .map { $0.portName }.joined(separator: ", ")
        if route.isEmpty { route = "iPhone hoparlörü" }
    }
}

@MainActor
final class VoiceAssistant: ObservableObject {
    @Published var listening = false
    @Published var transcript = "Merhaba. Size nasıl yardımcı olabilirim?"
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
    @Published var title = "Müzik seçilmedi"
    @Published var artist = "Müzik uygulamasından başlatın"
    @Published var playing = false
    private let player = MPMusicPlayerController.systemMusicPlayer

    func refresh() {
        title = player.nowPlayingItem?.title ?? "Müzik seçilmedi"
        artist = player.nowPlayingItem?.artist ?? "Müzik uygulamasından başlatın"
        playing = player.playbackState == .playing
    }
    func playPause() {
        player.playbackState == .playing ? player.pause() : player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.refresh() }
    }
    func next() { player.skipToNextItem(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.refresh() } }
    func previous() { player.skipToPreviousItem(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.refresh() } }
}

struct AutoDriveRoot: View {
    @EnvironmentObject private var audio: AudioRouteManager
    @EnvironmentObject private var voice: VoiceAssistant
    @StateObject private var media = MediaModel()
    @State private var tab = 0
    @State private var showAudioInfo = false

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
            bottomDock
        }
        .background(Color(red: 0.025, green: 0.035, blue: 0.055).ignoresSafeArea())
        .onAppear { audio.activate(); media.refresh() }
        .preferredColorScheme(.dark)
        .alert("Ses bağlantısı", isPresented: $showAudioInfo) {
            Button("Tamam", role: .cancel) { }
        } message: {
            Text("Aktif ses çıkışı: \(audio.route). AUX bağlantısı için uyumlu USB-C ses adaptörü kullanın.")
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Circle().fill(Color.cyan).frame(width: 6, height: 6)
                        .shadow(color: .cyan.opacity(0.8), radius: 5)
                    Text("AUTODRIVE").font(.system(size: 12, weight: .black, design: .rounded)).tracking(2.8)
                }
                Text(Date.now.formatted(date: .complete, time: .omitted).uppercased())
                    .font(.system(size: 8, weight: .medium)).tracking(1.1)
                    .foregroundStyle(.white.opacity(0.38))
            }
            Spacer()
            Button { showAudioInfo = true } label: {
                HStack(spacing: 7) {
                    Image(systemName: "waveform").foregroundStyle(.cyan)
                    Text(audio.active ? "SES HAZIR" : "SES").foregroundStyle(.white.opacity(0.8))
                }
                .font(.system(size: 9, weight: .bold)).tracking(1)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.08), lineWidth: 1))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 19).padding(.top, 13).padding(.bottom, 12)
    }

    private var dashboard: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 13) {
                HStack(spacing: 9) {
                    statusPill(icon: "car.fill", title: "2014 POLO", value: "1.2 TSI")
                    statusPill(icon: "sun.max.fill", title: "TAVAN", value: "SUNROOF")
                    statusPill(icon: "antenna.radiowaves.left.and.right", title: "PLAKA", value: "34 LL 1841")
                }
                heroVehicle
                HStack(spacing: 10) {
                    Button { tab = 1 } label: {
                        quickCard(icon: "map.fill", title: "Navigasyon", subtitle: "Haritayı aç", tint: .cyan)
                    }.buttonStyle(.plain)
                    Button { tab = 2 } label: {
                        quickCard(icon: "mic.fill", title: "Sesli komut", subtitle: "Türkçe asistan", tint: .purple)
                    }.buttonStyle(.plain)
                }
                mediaCard
                HStack(spacing: 10) {
                    Button { showAudioInfo = true } label: {
                        quickCard(icon: "speaker.wave.2.fill", title: "Ses çıkışı", subtitle: audio.route, tint: .green)
                    }.buttonStyle(.plain)
                    Button { tab = 3 } label: {
                        quickCard(icon: "slider.horizontal.3", title: "Sistem", subtitle: "Ayarları yönet", tint: .orange)
                    }.buttonStyle(.plain)
                }
                HStack(spacing: 7) {
                    Image(systemName: "info.circle")
                    Text("Araç bağlantısı olmadan hız, yakıt ve menzil değerleri gösterilmez.")
                }
                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.35))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
            .padding(.horizontal, 15).padding(.bottom, 18)
        }
    }

    private func statusPill(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 7, weight: .bold)).tracking(1)
                    .foregroundStyle(.white.opacity(0.4))
                Text(value).font(.system(size: 9, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 11)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.055), lineWidth: 1))
    }

    private var heroVehicle: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("2014  ·  POLO 1.2 TSI").font(.system(size: 8, weight: .bold)).tracking(2)
                        .foregroundStyle(.cyan)
                    Text("Volkswagen Polo").font(.system(size: 24, weight: .semibold, design: .rounded))
                    Text("1.2 TSI  ·  Beyaz  ·  Panoramik sunroof  ·  34 LL 1841")
                        .font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("P").font(.system(size: 31, weight: .light, design: .rounded))
                    Text("VİTES").font(.system(size: 8, weight: .bold)).tracking(1.5)
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            PoloIllustration()
                .frame(height: 218)
                .padding(.top, 8)
            HStack(spacing: 0) {
                vehicleDetail("1.2 TSI", "BENZİN")
                Spacer()
                vehicleDetail("—", "DIŞ SICAKLIK")
                Spacer()
                vehicleDetail("SUNROOF", "PANORAMİK TAVAN")
            }
            .padding(.top, 8)
        }
        .padding(19)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 26).fill(
                    LinearGradient(colors: [Color(red: 0.10, green: 0.16, blue: 0.23), Color(red: 0.045, green: 0.065, blue: 0.095)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                RadialGradient(colors: [.cyan.opacity(0.15), .clear], center: .init(x: 0.78, y: 0.65), startRadius: 2, endRadius: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 26))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.12), lineWidth: 1))
    }

    private func vehicleDetail(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 11, weight: .semibold))
            Text(label).font(.system(size: 7, weight: .bold)).tracking(1)
                .foregroundStyle(.white.opacity(0.38))
        }
    }

    private var mediaCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("ŞİMDİ ÇALIYOR", systemImage: "waveform")
                    .font(.system(size: 8, weight: .bold)).tracking(1.8)
                    .foregroundStyle(.white.opacity(0.48))
                Spacer()
                Image(systemName: "music.note").foregroundStyle(.cyan).font(.system(size: 13))
            }
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(
                        LinearGradient(colors: [.indigo.opacity(0.7), .cyan.opacity(0.35), .black],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "music.note").font(.system(size: 21, weight: .light))
                }.frame(width: 53, height: 53)
                VStack(alignment: .leading, spacing: 4) {
                    Text(media.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(media.artist).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
                Spacer()
                Button { media.previous() } label: { Image(systemName: "backward.end.fill") }
                    .font(.system(size: 14)).foregroundStyle(.white.opacity(0.75))
                Button { media.playPause() } label: {
                    Image(systemName: media.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 39, height: 39).background(.white, in: Circle())
                }.buttonStyle(.plain)
                Button { media.next() } label: { Image(systemName: "forward.end.fill") }
                    .font(.system(size: 14)).foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(15).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.06), lineWidth: 1))
    }

    private func quickCard(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint).frame(width: 35, height: 35)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                Text(subtitle).font(.system(size: 8)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white.opacity(0.28))
        }
        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.06), lineWidth: 1))
    }

    private var mapScreen: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NAVİGASYON").font(.system(size: 10, weight: .bold)).tracking(2)
                .foregroundStyle(.cyan).padding(.horizontal, 16).padding(.top, 8)
            Map { UserAnnotation() }
                .mapStyle(.standard(elevation: .realistic))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, 12).padding(.bottom, 12)
        }
    }

    private var assistant: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle().fill(.cyan.opacity(voice.listening ? 0.15 : 0.07)).frame(width: 170, height: 170)
                Circle().stroke(.cyan.opacity(0.25), lineWidth: 1).frame(width: 140, height: 140)
                Image(systemName: voice.listening ? "waveform" : "mic.fill")
                    .font(.system(size: 42, weight: .light)).foregroundStyle(.cyan)
            }
            Text(voice.listening ? "SİZİ DİNLİYORUM" : "AUTODRIVE ASİSTAN")
                .font(.system(size: 11, weight: .bold)).tracking(2.5)
            Text(voice.transcript).font(.system(size: 15)).foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center).padding(.horizontal, 26)
            Button { voice.toggle() } label: {
                Text(voice.listening ? "DİNLEMEYİ DURDUR" : "KONUŞMAYA BAŞLA")
                    .font(.system(size: 10, weight: .bold)).tracking(1.3)
                    .foregroundStyle(.black).padding(.horizontal, 25).padding(.vertical, 15)
                    .background(LinearGradient(colors: [.cyan, .white], startPoint: .leading, endPoint: .trailing), in: Capsule())
            }.buttonStyle(.plain)
            Spacer()
            Text("Türkçe konuşma tanıma  ·  iPhone mikrofonu")
                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("ARAÇ VE SİSTEM").font(.system(size: 10, weight: .bold)).tracking(2)
                    .foregroundStyle(.cyan).padding(.bottom, 5)
                settingRow("Araç profili", "Volkswagen Polo 1.2 TSI · 2014", "car.side.fill")
                settingRow("Gövde rengi", "Beyaz", "paintpalette.fill")
                settingRow("Cam tavan", "Sunroof", "sun.max.fill")
                settingRow("Mikrofon", "iPhone mikrofonu", "mic.fill")
                settingRow("Ses çıkışı", audio.route, "speaker.wave.2.fill")
                Button { audio.activate() } label: {
                    Label("SES BAĞLANTISINI YENİLE", systemImage: "arrow.clockwise")
                        .font(.system(size: 10, weight: .bold)).tracking(1)
                        .foregroundStyle(.black).frame(maxWidth: .infinity).padding(15)
                        .background(.cyan, in: RoundedRectangle(cornerRadius: 13))
                }.buttonStyle(.plain).padding(.top, 5)
                Text("AutoDrive bağımsız bir iPhone kokpitidir. CAN/OBD bağlantısı kurulana kadar hız, yakıt ve klima verileri gösterilmez.")
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4)).padding(.top, 8)
            }.padding(16)
        }
    }

    private func settingRow(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.cyan).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 11, weight: .semibold))
                Text(value).font(.system(size: 9)).foregroundStyle(.white.opacity(0.42)).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.white.opacity(0.3))
        }
        .padding(14).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
    }

    private var bottomDock: some View {
        HStack(spacing: 0) {
            dockButton("car.side.fill", "ARAÇ", 0)
            dockButton("map.fill", "HARİTA", 1)
            dockButton("waveform", "ASİSTAN", 2)
            dockButton("gearshape.fill", "AYARLAR", 3)
        }
        .padding(.top, 10).padding(.bottom, 7)
        .background(Color(red: 0.035, green: 0.045, blue: 0.065))
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
    }

    private func dockButton(_ icon: String, _ title: String, _ index: Int) -> some View {
        Button { tab = index } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                Text(title).font(.system(size: 8, weight: .bold)).tracking(0.8)
            }
            .foregroundStyle(tab == index ? .cyan : .white.opacity(0.36))
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct PoloIllustration: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Ellipse().fill(.black.opacity(0.55)).frame(width: w * 0.83, height: 17)
                    .blur(radius: 10).offset(x: 3, y: h * 0.34)
                Ellipse().fill(.cyan.opacity(0.12)).frame(width: w * 0.72, height: 12)
                    .blur(radius: 18).offset(x: 8, y: h * 0.30)
                // Body silhouette: compact 2014 Polo hatchback, front three-quarter inspired.
                Path { p in
                    p.move(to: CGPoint(x: w*0.09, y: h*0.70))
                    p.addLine(to: CGPoint(x: w*0.14, y: h*0.58))
                    p.addQuadCurve(to: CGPoint(x: w*0.27, y: h*0.49), control: CGPoint(x: w*0.18, y: h*0.50))
                    p.addLine(to: CGPoint(x: w*0.38, y: h*0.25))
                    p.addQuadCurve(to: CGPoint(x: w*0.66, y: h*0.23), control: CGPoint(x: w*0.49, y: h*0.16))
                    p.addLine(to: CGPoint(x: w*0.80, y: h*0.49))
                    p.addLine(to: CGPoint(x: w*0.91, y: h*0.56))
                    p.addQuadCurve(to: CGPoint(x: w*0.95, y: h*0.69), control: CGPoint(x: w*0.97, y: h*0.60))
                    p.addLine(to: CGPoint(x: w*0.91, y: h*0.77))
                    p.addLine(to: CGPoint(x: w*0.12, y: h*0.77))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color.white, Color(red: 0.76, green: 0.81, blue: 0.87), Color(red: 0.36, green: 0.43, blue: 0.52)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    Path { p in
                        p.move(to: CGPoint(x: w*0.09, y: h*0.70))
                        p.addLine(to: CGPoint(x: w*0.14, y: h*0.58))
                        p.addQuadCurve(to: CGPoint(x: w*0.27, y: h*0.49), control: CGPoint(x: w*0.18, y: h*0.50))
                        p.addLine(to: CGPoint(x: w*0.38, y: h*0.25))
                        p.addQuadCurve(to: CGPoint(x: w*0.66, y: h*0.23), control: CGPoint(x: w*0.49, y: h*0.16))
                        p.addLine(to: CGPoint(x: w*0.80, y: h*0.49))
                        p.addLine(to: CGPoint(x: w*0.91, y: h*0.56))
                        p.addQuadCurve(to: CGPoint(x: w*0.95, y: h*0.69), control: CGPoint(x: w*0.97, y: h*0.60))
                    }.stroke(.white.opacity(0.75), lineWidth: 1.3)
                }
                // Dark panoramic sunroof, clearly visible on roof.
                Path { p in
                    p.move(to: CGPoint(x: w*0.405, y: h*0.255))
                    p.addQuadCurve(to: CGPoint(x: w*0.625, y: h*0.25), control: CGPoint(x: w*0.51, y: h*0.205))
                    p.addLine(to: CGPoint(x: w*0.69, y: h*0.43))
                    p.addLine(to: CGPoint(x: w*0.34, y: h*0.43))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(red: 0.025, green: 0.055, blue: 0.09), Color(red: 0.15, green: 0.24, blue: 0.31)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    Path { p in
                        p.move(to: CGPoint(x: w*0.405, y: h*0.255))
                        p.addQuadCurve(to: CGPoint(x: w*0.625, y: h*0.25), control: CGPoint(x: w*0.51, y: h*0.205))
                        p.addLine(to: CGPoint(x: w*0.69, y: h*0.43))
                    }.stroke(.white.opacity(0.42), lineWidth: 1)
                }
                // Windscreen and side glass.
                Path { p in
                    p.move(to: CGPoint(x: w*0.665, y: h*0.27))
                    p.addLine(to: CGPoint(x: w*0.785, y: h*0.49))
                    p.addLine(to: CGPoint(x: w*0.70, y: h*0.48))
                    p.addLine(to: CGPoint(x: w*0.635, y: h*0.27))
                    p.closeSubpath()
                }.fill(Color(red: 0.035, green: 0.09, blue: 0.14))
                Path { p in
                    p.move(to: CGPoint(x: w*0.30, y: h*0.48))
                    p.addLine(to: CGPoint(x: w*0.39, y: h*0.28))
                    p.addLine(to: CGPoint(x: w*0.49, y: h*0.28))
                    p.addLine(to: CGPoint(x: w*0.49, y: h*0.48))
                    p.closeSubpath()
                    p.move(to: CGPoint(x: w*0.51, y: h*0.28))
                    p.addLine(to: CGPoint(x: w*0.625, y: h*0.28))
                    p.addLine(to: CGPoint(x: w*0.69, y: h*0.48))
                    p.addLine(to: CGPoint(x: w*0.51, y: h*0.48))
                    p.closeSubpath()
                }.fill(Color(red: 0.025, green: 0.075, blue: 0.12))
                // Door seam, mirror, handles.
                Path { p in
                    p.move(to: CGPoint(x: w*0.50, y: h*0.49))
                    p.addLine(to: CGPoint(x: w*0.50, y: h*0.73))
                    p.move(to: CGPoint(x: w*0.70, y: h*0.49))
                    p.addLine(to: CGPoint(x: w*0.74, y: h*0.72))
                }.stroke(.black.opacity(0.25), lineWidth: 1)
                Capsule().fill(.white).frame(width: w*0.07, height: h*0.035)
                    .position(x: w*0.60, y: h*0.56)
                Ellipse().fill(Color.white).frame(width: w*0.09, height: h*0.05)
                    .overlay(Ellipse().stroke(.gray.opacity(0.5), lineWidth: 1))
                    .position(x: w*0.79, y: h*0.48)
                // Wheels.
                ForEach([0.28, 0.77], id: \.self) { x in
                    Circle().fill(Color(red: 0.015, green: 0.02, blue: 0.03))
                        .frame(width: h*0.37, height: h*0.37)
                        .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 2))
                        .overlay(Circle().fill(LinearGradient(colors: [.gray, .black], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: h*0.20, height: h*0.20))
                        .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1).padding(h*0.10))
                        .position(x: w*x, y: h*0.72)
                }
                // Headlights and tail lamps.
                Capsule().fill(Color(red: 0.78, green: 0.92, blue: 1))
                    .frame(width: w*0.075, height: h*0.035).rotationEffect(.degrees(-12))
                    .shadow(color: .cyan.opacity(0.9), radius: 7)
                    .position(x: w*0.89, y: h*0.60)
                Capsule().fill(Color(red: 1, green: 0.16, blue: 0.12))
                    .frame(width: w*0.045, height: h*0.035).rotationEffect(.degrees(-12))
                    .shadow(color: .red.opacity(0.8), radius: 5)
                    .position(x: w*0.13, y: h*0.62)
                // Front grille and Turkish license plate.
                Capsule().fill(Color(red: 0.045, green: 0.055, blue: 0.07))
                    .frame(width: w*0.12, height: h*0.055)
                    .position(x: w*0.91, y: h*0.68)
                RoundedRectangle(cornerRadius: 2).fill(.white)
                    .frame(width: w*0.105, height: h*0.055)
                    .overlay(HStack(spacing: 1) {
                        Text("TR").font(.system(size: h*0.022, weight: .black))
                            .foregroundStyle(.white).padding(.horizontal, 2).background(Color.blue)
                        Text("34 LL 1841").font(.system(size: h*0.026, weight: .black, design: .rounded))
                            .foregroundStyle(.black).minimumScaleFactor(0.65).lineLimit(1)
                    }.padding(.horizontal, 1))
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(.black.opacity(0.45), lineWidth: 0.6))
                    .position(x: w*0.865, y: h*0.705)
                Circle().fill(Color.white).frame(width: h*0.09, height: h*0.09)
                    .overlay(Circle().stroke(.gray, lineWidth: 1))
                    .overlay(Text("VW").font(.system(size: h*0.045, weight: .bold, design: .rounded)).foregroundStyle(.black))
                    .position(x: w*0.925, y: h*0.63)
            }
            .frame(width: w, height: h)
        }
        .accessibilityLabel("Beyaz 2014 Volkswagen Polo 1.2 TSI, panoramik sunroof")
    }
}
