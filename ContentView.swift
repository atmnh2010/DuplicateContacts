import SwiftUI
import AVFoundation
import PhotosUI
import Photos
import CoreText
import UIKit
import UniformTypeIdentifiers

// مونتاج 1.0: محرّر خفيف لمقاطع تيك توك.
// قصّ، نصوص عربية بخطوط مفتوحة المصدر وإطارات، وتصدير 1080×1920
// بمعدل إطارات المصدر حتى 60fps مع حرق النصوص في الفيديو.

// MARK: - الخطوط العربية

struct ArabicFont: Identifiable, Hashable {
    let id: String          // اسم ملف الخط بدون الامتداد
    let displayName: String // الاسم المعروض في الواجهة
    let fileName: String
}

enum ArabicFonts {
    static let all: [ArabicFont] = [
        ArabicFont(id: "Tajawal-Bold", displayName: "تجول", fileName: "Tajawal-Bold.ttf"),
        ArabicFont(id: "Almarai-ExtraBold", displayName: "المراعي", fileName: "Almarai-ExtraBold.ttf"),
        ArabicFont(id: "Amiri-Bold", displayName: "أميري", fileName: "Amiri-Bold.ttf"),
        ArabicFont(id: "ArefRuqaa-Bold", displayName: "عارف رقعة", fileName: "ArefRuqaa-Bold.ttf"),
        ArabicFont(id: "Rakkas-Regular", displayName: "رقّاص", fileName: "Rakkas-Regular.ttf"),
        ArabicFont(id: "Katibeh-Regular", displayName: "كاتبه", fileName: "Katibeh-Regular.ttf"),
        ArabicFont(id: "Mirza-Bold", displayName: "ميرزا", fileName: "Mirza-Bold.ttf"),
    ]

    /// اسم PostScript الفعلي لكل ملف بعد التسجيل (قد يختلف عن اسم الملف).
    private(set) static var postScriptNames: [String: String] = [:]
    private static var didRegister = false

    static func registerAll() {
        guard !didRegister else { return }
        didRegister = true
        for font in all {
            guard let url = fontURL(fileName: font.fileName) else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
               let first = descriptors.first,
               let name = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String {
                postScriptNames[font.id] = name
            }
        }
    }

    private static func fontURL(fileName: String) -> URL? {
        let base = (fileName as NSString).deletingPathExtension
        // الخطوط قد تكون في مجلد Fonts داخل الحزمة أو في جذرها حسب طريقة النسخ.
        return Bundle.main.url(forResource: base, withExtension: "ttf", subdirectory: "Fonts")
            ?? Bundle.main.url(forResource: base, withExtension: "ttf")
    }

    static func uiFont(id: String, size: CGFloat) -> UIFont {
        registerAll()
        if let name = postScriptNames[id], let font = UIFont(name: name, size: size) {
            return font
        }
        if let font = UIFont(name: id, size: size) {
            return font
        }
        return .systemFont(ofSize: size, weight: .bold)
    }

    static func swiftUIFont(id: String, size: CGFloat) -> Font {
        registerAll()
        if let name = postScriptNames[id] {
            return .custom(name, size: size)
        }
        return .custom(id, size: size)
    }
}

// MARK: - النماذج

enum FrameStyle: String, CaseIterable, Identifiable {
    case none, translucent, solid, border, shadow, bottomBar
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "بدون"
        case .translucent: return "خلفية شفافة"
        case .solid: return "خلفية مصمتة"
        case .border: return "إطار حدودي"
        case .shadow: return "ظل قوي"
        case .bottomBar: return "شريط سفلي"
        }
    }
}

struct TextOverlay: Identifiable, Equatable {
    let id = UUID()
    var text: String = "نص جديد"
    var fontID: String = ArabicFonts.all[0].id
    /// حجم الخط بمقياس عرض التصدير 1080.
    var fontSize: Double = 76
    var colorHex: String = "FFFFFF"
    var frameStyle: FrameStyle = .translucent
    /// مركز النص كنسبة من أبعاد الإطار (0...1)، الأصل أعلى اليسار كما في المعاينة.
    var positionX: Double = 0.5
    var positionY: Double = 0.72
    /// وقت الظهور والاختفاء بالثواني من بداية المقطع بعد القصّ.
    var startTime: Double = 0
    var endTime: Double = 0 // 0 تعني حتى نهاية المقطع
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex, radix: 16) ?? 0xFFFFFF
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
    var uiColor: UIColor { UIColor(self) }
}

let textColorPalette: [String] = [
    "FFFFFF", "000000", "FFD60A", "FF453A", "FF9F0A",
    "30D158", "64D2FF", "0A84FF", "BF5AF2", "FF375F",
]

// MARK: - اختيار ملف فيديو من المكتبة

struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked-\(UUID().uuidString).mov")
            if FileManager.default.fileExists(atPath: copy.path) {
                try FileManager.default.removeItem(at: copy)
            }
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

// MARK: - حالة المحرّر

@MainActor
final class EditorState: ObservableObject {
    @Published var player: AVPlayer?
    @Published var sourceURL: URL?
    @Published var duration: Double = 0
    @Published var sourceFPS: Double = 30
    @Published var sourceSize: CGSize = .zero
    @Published var trimStart: Double = 0
    @Published var trimEnd: Double = 0
    @Published var fillFrame = true
    @Published var showSafeArea = true
    @Published var overlays: [TextOverlay] = []
    @Published var selectedOverlayID: UUID?
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var isLoading = false
    @Published var isExporting = false
    @Published var exportProgress: Double = 0
    @Published var exportedURL: URL?
    @Published var exportedInfo: String?
    @Published var errorMessage: String?
    @Published var resultMessage: String?

    private var timeObserver: Any?
    private var exportSession: AVAssetExportSession?
    private var progressTimer: Timer?

    var trimmedDuration: Double { max(trimEnd - trimStart, 0) }
    var exportFPS: Int { Int(min(max(sourceFPS.rounded(), 1), 60)) }

    var selectedOverlay: TextOverlay? {
        overlays.first { $0.id == selectedOverlayID }
    }

    func load(url: URL) async {
        isLoading = true
        exportedURL = nil
        exportedInfo = nil
        defer { isLoading = false }
        let asset = AVURLAsset(url: url)
        do {
            let loadedDuration = try await asset.load(.duration)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard let track = tracks.first else {
                errorMessage = "لم نجد مسار فيديو في هذا الملف."
                return
            }
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let fps = try await track.load(.nominalFrameRate)
            let oriented = CGRect(origin: .zero, size: size).applying(transform)
            sourceURL = url
            duration = loadedDuration.seconds.isFinite ? loadedDuration.seconds : 0
            sourceSize = CGSize(width: abs(oriented.width), height: abs(oriented.height))
            sourceFPS = fps > 0 ? Double(fps) : 30
            trimStart = 0
            trimEnd = duration
            overlays = []
            selectedOverlayID = nil
            setupPlayer(url: url)
        } catch {
            errorMessage = "تعذّرت قراءة الفيديو: \(error.localizedDescription)"
        }
    }

    private func setupPlayer(url: URL) {
        if let observer = timeObserver, let old = player {
            old.removeTimeObserver(observer)
        }
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.actionAtItemEnd = .pause
        player = newPlayer
        isPlaying = false
        currentTime = trimStart
        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = time.seconds
                if self.isPlaying, time.seconds >= self.trimEnd {
                    self.pause()
                    self.seek(to: self.trimStart)
                }
            }
        }
    }

    func togglePlay() {
        guard let player else { return }
        if isPlaying {
            pause()
        } else {
            if currentTime >= trimEnd - 0.05 || currentTime < trimStart {
                seek(to: trimStart)
            }
            player.play()
            isPlaying = true
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        player?.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    func addOverlay() {
        var overlay = TextOverlay()
        overlay.startTime = max(currentTime - trimStart, 0)
        overlays.append(overlay)
        selectedOverlayID = overlay.id
    }

    func updateSelected(_ mutate: (inout TextOverlay) -> Void) {
        guard let id = selectedOverlayID,
              let index = overlays.firstIndex(where: { $0.id == id }) else { return }
        mutate(&overlays[index])
    }

    func deleteSelected() {
        overlays.removeAll { $0.id == selectedOverlayID }
        selectedOverlayID = overlays.last?.id
    }
}

// MARK: - التصدير

extension EditorState {
    func exportVideo() async {
        guard let sourceURL, !isExporting else { return }
        pause()
        isExporting = true
        exportProgress = 0
        exportedURL = nil
        exportedInfo = nil
        defer {
            isExporting = false
            progressTimer?.invalidate()
            progressTimer = nil
            exportSession = nil
        }

        let renderSize = CGSize(width: 1080, height: 1920)
        let asset = AVURLAsset(url: sourceURL)
        do {
            let composition = AVMutableComposition()
            let start = CMTime(seconds: trimStart, preferredTimescale: 600)
            let length = CMTime(seconds: trimmedDuration, preferredTimescale: 600)
            let range = CMTimeRange(start: start, duration: length)

            guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first,
                  let compVideo = composition.addMutableTrack(
                    withMediaType: .video,
                    preferredTrackID: kCMPersistentTrackID_Invalid
                  ) else {
                errorMessage = "تعذّر تجهيز مسار الفيديو للتصدير."
                return
            }
            try compVideo.insertTimeRange(range, of: sourceVideo, at: .zero)

            if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first,
               let compAudio = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
               ) {
                try? compAudio.insertTimeRange(range, of: sourceAudio, at: .zero)
            }

            let naturalSize = try await sourceVideo.load(.naturalSize)
            let preferred = try await sourceVideo.load(.preferredTransform)
            let orientedBounds = CGRect(origin: .zero, size: naturalSize).applying(preferred)
            let orientedSize = CGSize(width: abs(orientedBounds.width), height: abs(orientedBounds.height))
            guard orientedSize.width > 0, orientedSize.height > 0 else {
                errorMessage = "أبعاد الفيديو غير صالحة للتصدير."
                return
            }
            let scaleX = renderSize.width / orientedSize.width
            let scaleY = renderSize.height / orientedSize.height
            let scale = fillFrame ? max(scaleX, scaleY) : min(scaleX, scaleY)
            let tx = (renderSize.width - orientedSize.width * scale) / 2 - orientedBounds.minX * scale
            let ty = (renderSize.height - orientedSize.height * scale) / 2 - orientedBounds.minY * scale
            let transform = preferred
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: tx, y: ty))

            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: length)
            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideo)
            layerInstruction.setTransform(transform, at: .zero)
            instruction.layerInstructions = [layerInstruction]

            let videoComposition = AVMutableVideoComposition()
            videoComposition.renderSize = renderSize
            videoComposition.renderScale = 1
            videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(exportFPS))
            videoComposition.instructions = [instruction]
            videoComposition.backgroundColor = UIColor.black.cgColor
            // SDR / Rec.709 لتقليل تغيّر الألوان عند إعادة ترميز تيك توك.
            videoComposition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            videoComposition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            videoComposition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2

            if !overlays.isEmpty {
                let parentLayer = CALayer()
                parentLayer.frame = CGRect(origin: .zero, size: renderSize)
                let videoLayer = CALayer()
                videoLayer.frame = CGRect(origin: .zero, size: renderSize)
                parentLayer.addSublayer(videoLayer)
                for overlay in overlays {
                    parentLayer.addSublayer(
                        makeOverlayLayer(overlay, renderSize: renderSize, totalDuration: trimmedDuration)
                    )
                }
                videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
                    postProcessingAsVideoLayer: videoLayer,
                    in: parentLayer
                )
            }

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("montage-\(Int(Date().timeIntervalSince1970)).mp4")
            guard let session = AVAssetExportSession(
                asset: composition,
                presetName: AVAssetExportPresetHighestQuality
            ) else {
                errorMessage = "تعذّر إنشاء جلسة التصدير على هذا الجهاز."
                return
            }
            session.outputURL = outputURL
            session.outputFileType = .mp4
            session.videoComposition = videoComposition
            session.shouldOptimizeForNetworkUse = true
            exportSession = session

            progressTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let active = self.exportSession else { return }
                    self.exportProgress = Double(active.progress)
                }
            }

            await withCheckedContinuation { continuation in
                session.exportAsynchronously {
                    continuation.resume()
                }
            }
            exportProgress = Double(session.progress)
            switch session.status {
            case .completed:
                exportedURL = outputURL
                exportedInfo = await describeExportedFile(at: outputURL)
                resultMessage = "تم التصدير بنجاح. احفظه في الصور أو شاركه مباشرة إلى تيك توك."
            case .cancelled:
                errorMessage = "أُلغي التصدير."
            default:
                errorMessage = "فشل التصدير: \(session.error?.localizedDescription ?? "خطأ غير معروف")"
            }
        } catch {
            errorMessage = "فشل التصدير: \(error.localizedDescription)"
        }
    }

    /// طبقة نص واحدة بإحداثيات CoreAnimation (الأصل أسفل اليسار)،
    /// بينما موضع المعاينة في SwiftUI أصله أعلى اليسار، لذا نقلب Y هنا.
    private func makeOverlayLayer(_ overlay: TextOverlay, renderSize: CGSize, totalDuration: Double) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: renderSize)

        let font = ArabicFonts.uiFont(id: overlay.fontID, size: CGFloat(overlay.fontSize))
        let maxTextWidth = renderSize.width * 0.88
        let textBounds = (overlay.text as NSString).boundingRect(
            with: CGSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        let textWidth = min(ceil(textBounds.width) + 8, maxTextWidth)
        let textHeight = ceil(textBounds.height) + 8
        let centerX = CGFloat(overlay.positionX) * renderSize.width
        let centerYFromTop = CGFloat(overlay.positionY) * renderSize.height
        // قلب Y: مركز النص من الأسفل في إحداثيات CALayer.
        let centerYFromBottom = renderSize.height - centerYFromTop
        let padding: CGFloat = 28

        if overlay.frameStyle != .none && overlay.frameStyle != .shadow {
            let background = CALayer()
            let isBar = overlay.frameStyle == .bottomBar
            let bgWidth = isBar ? renderSize.width : textWidth + padding * 2
            let bgHeight = textHeight + padding * 1.2
            background.frame = CGRect(
                x: centerX - bgWidth / 2,
                y: centerYFromBottom - bgHeight / 2,
                width: bgWidth,
                height: bgHeight
            )
            switch overlay.frameStyle {
            case .translucent:
                background.backgroundColor = UIColor.black.withAlphaComponent(0.45).cgColor
                background.cornerRadius = 28
            case .solid:
                background.backgroundColor = UIColor.black.cgColor
                background.cornerRadius = 28
            case .border:
                background.backgroundColor = UIColor.clear.cgColor
                background.borderColor = Color(hex: overlay.colorHex).uiColor.cgColor
                background.borderWidth = 5
                background.cornerRadius = 28
            case .bottomBar:
                background.backgroundColor = UIColor.black.withAlphaComponent(0.55).cgColor
                background.cornerRadius = 0
            case .none, .shadow:
                break
            }
            container.addSublayer(background)
        }

        let textLayer = CATextLayer()
        textLayer.string = overlay.text
        textLayer.font = font
        textLayer.fontSize = CGFloat(overlay.fontSize)
        textLayer.foregroundColor = Color(hex: overlay.colorHex).uiColor.cgColor
        textLayer.alignmentMode = .center
        textLayer.isWrapped = true
        textLayer.truncationMode = .none
        textLayer.contentsScale = 2
        textLayer.frame = CGRect(
            x: centerX - textWidth / 2,
            y: centerYFromBottom - textHeight / 2,
            width: textWidth,
            height: textHeight
        )
        if overlay.frameStyle == .shadow {
            textLayer.shadowColor = UIColor.black.cgColor
            textLayer.shadowOpacity = 0.9
            textLayer.shadowRadius = 10
            textLayer.shadowOffset = CGSize(width: 0, height: -4)
        }
        container.addSublayer(textLayer)

        // توقيت الظهور والاختفاء على خط زمن المقطع بعد القصّ.
        let total = max(totalDuration, 0.1)
        let start = min(max(overlay.startTime, 0), total)
        let end = overlay.endTime > 0 ? min(max(overlay.endTime, start + 0.1), total) : total
        if start > 0.01 || end < total - 0.01 {
            let epsilon = 0.001
            let startFraction = min(max(start / total, epsilon), 1 - epsilon)
            let endFraction = min(max(end / total, startFraction + epsilon), 1)
            let animation = CAKeyframeAnimation(keyPath: "opacity")
            animation.values = [0, 0, 1, 1, 0]
            animation.keyTimes = [
                0,
                NSNumber(value: max(startFraction - epsilon, 0)),
                NSNumber(value: startFraction),
                NSNumber(value: endFraction),
                1,
            ]
            animation.beginTime = AVCoreAnimationBeginTimeAtZero
            animation.duration = total
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            container.opacity = 0
            container.add(animation, forKey: "visibility")
        }
        return container
    }

    private func describeExportedFile(at url: URL) async -> String {
        let asset = AVURLAsset(url: url)
        var parts: [String] = ["1080×1920"]
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let fps = try? await track.load(.nominalFrameRate), fps > 0 {
            parts.append("\(Int(fps.rounded()))fps")
        }
        if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber {
            let mb = Double(size.int64Value) / 1_000_000
            parts.append(String(format: "%.1f MB", mb))
        }
        return parts.joined(separator: " • ")
    }

    func saveExportedToPhotos() async {
        guard let exportedURL else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            errorMessage = "إذن حفظ الصور مرفوض. فعّله من الإعدادات ← الخصوصية والأمان ← الصور ← مونتاج."
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: exportedURL)
            }
            resultMessage = "حُفظ الفيديو في الصور. افتح تيك توك وارفعه من مكتبتك، وفعّل الرفع عالي الجودة من خيارات إضافية عند النشر."
        } catch {
            errorMessage = "تعذّر الحفظ في الصور: \(error.localizedDescription)"
        }
    }
}

// MARK: - مكوّنات مشتركة

struct AppearanceToggleButton: View {
    @AppStorage("appearanceMode") private var appearanceMode = "system"
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            appearanceMode = (colorScheme == .dark) ? "light" : "dark"
        } label: {
            Image(systemName: colorScheme == .dark ? "sun.max.fill" : "moon.fill")
        }
        .accessibilityLabel(colorScheme == .dark ? "الوضع النهاري" : "الوضع الليلي")
    }
}

struct RightsFooterView: View {
    var body: some View {
        Text("الحقوق محفوظة أبوتركي")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - معاينة الفيديو

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let fillFrame: Bool

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fillFrame ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
        view.playerLayer.videoGravity = fillFrame ? .resizeAspectFill : .resizeAspect
    }
}

struct OverlayTextView: View {
    let overlay: TextOverlay
    let previewWidth: CGFloat
    let isSelected: Bool

    private var scale: CGFloat { previewWidth / 1080 }
    private var fontSize: CGFloat { CGFloat(overlay.fontSize) * scale }

    var body: some View {
        Text(overlay.text.isEmpty ? " " : overlay.text)
            .font(ArabicFonts.swiftUIFont(id: overlay.fontID, size: fontSize))
            .foregroundStyle(Color(hex: overlay.colorHex))
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .frame(maxWidth: previewWidth * 0.88)
            .padding(.horizontal, overlay.frameStyle == .bottomBar ? 0 : 14 * scale * 2)
            .padding(.vertical, 10 * scale * 2)
            .background { frameBackground }
            .shadow(
                color: overlay.frameStyle == .shadow ? .black.opacity(0.9) : .clear,
                radius: overlay.frameStyle == .shadow ? 6 : 0,
                y: overlay.frameStyle == .shadow ? 3 : 0
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var frameBackground: some View {
        switch overlay.frameStyle {
        case .none, .shadow:
            Color.clear
        case .translucent:
            RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.45))
        case .solid:
            RoundedRectangle(cornerRadius: 14).fill(Color.black)
        case .border:
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color(hex: overlay.colorHex), lineWidth: 2)
        case .bottomBar:
            Rectangle().fill(Color.black.opacity(0.55))
                .frame(width: previewWidth)
        }
    }
}

struct SafeAreaGuideView: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                // شريط أيقونات تيك توك على اليمين في الواجهة العربية/الإنجليزية.
                Rectangle()
                    .stroke(Color.red.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .frame(width: w * 0.16, height: h)
                    .position(x: w - w * 0.08, y: h / 2)
                // منطقة الوصف والتعليقات في الأسفل.
                Rectangle()
                    .stroke(Color.red.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .frame(width: w, height: h * 0.26)
                    .position(x: w / 2, y: h - h * 0.13)
                // شريط البحث/التبويبات في الأعلى.
                Rectangle()
                    .stroke(Color.orange.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .frame(width: w, height: h * 0.11)
                    .position(x: w / 2, y: h * 0.055)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - الواجهة الرئيسية

struct ContentView: View {
    @StateObject private var editor = EditorState()
    @AppStorage("appearanceMode") private var appearanceMode = "system"
    @State private var pickerItem: PhotosPickerItem?
    @State private var showShareSheet = false
    @State private var showTips = false

    private var preferredScheme: ColorScheme? {
        switch appearanceMode {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    headerCard
                    previewSection
                    if editor.sourceURL != nil {
                        playbackControls
                        trimSection
                        frameSection
                        textsSection
                        if editor.selectedOverlay != nil {
                            overlayEditorSection
                        }
                        exportSection
                    }
                    tipsSection
                    RightsFooterView()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("مونتاج")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    AppearanceToggleButton()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showTips = true
                    } label: {
                        Image(systemName: "lightbulb")
                    }
                    .accessibilityLabel("نصائح الرفع بجودة عالية")
                }
            }
            .sheet(isPresented: $showTips) {
                TipsView()
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = editor.exportedURL {
                    ShareSheet(items: [url])
                }
            }
            .alert("حدث خطأ", isPresented: Binding(
                get: { editor.errorMessage != nil },
                set: { if !$0 { editor.errorMessage = nil } }
            )) {
                Button("حسناً", role: .cancel) { editor.errorMessage = nil }
            } message: {
                Text(editor.errorMessage ?? "")
            }
            .alert("تم", isPresented: Binding(
                get: { editor.resultMessage != nil },
                set: { if !$0 { editor.resultMessage = nil } }
            )) {
                Button("حسناً", role: .cancel) { editor.resultMessage = nil }
            } message: {
                Text(editor.resultMessage ?? "")
            }
        }
        .tint(Color(red: 0, green: 0.72, blue: 0.68))
        .preferredColorScheme(preferredScheme)
        .onChange(of: pickerItem) { newItem in
            guard let newItem else { return }
            Task {
                if let movie = try? await newItem.loadTransferable(type: PickedMovie.self) {
                    await editor.load(url: movie.url)
                } else {
                    editor.errorMessage = "تعذّر تحميل الفيديو المختار من المكتبة."
                }
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("مونتاج")
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
            Text("قصّ مقطعك، اكتب عليه بخطوط عربية جميلة، وصدّره 1080×1920 بجودة عالية لتيك توك.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            LinearGradient(
                colors: [Color(red: 0, green: 0.62, blue: 0.60), Color(red: 0.05, green: 0.35, blue: 0.75)],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var previewSection: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let width = geo.size.width
                let height = width * 16 / 9
                ZStack {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(Color.black)
                    if let player = editor.player {
                        PlayerLayerView(player: player, fillFrame: editor.fillFrame)
                            .frame(width: width, height: height)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                        ForEach(editor.overlays) { overlay in
                            if isOverlayVisibleNow(overlay) {
                                OverlayTextView(
                                    overlay: overlay,
                                    previewWidth: width,
                                    isSelected: overlay.id == editor.selectedOverlayID
                                )
                                .position(
                                    x: CGFloat(overlay.positionX) * width,
                                    y: CGFloat(overlay.positionY) * height
                                )
                                .gesture(dragGesture(for: overlay, width: width, height: height))
                                .onTapGesture { editor.selectedOverlayID = overlay.id }
                            }
                        }
                        if editor.showSafeArea {
                            SafeAreaGuideView()
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                        }
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "film.stack")
                                .font(.system(size: 44))
                                .foregroundStyle(.white.opacity(0.7))
                            Text(editor.isLoading ? "جارٍ تحميل الفيديو…" : "اختر فيديو للبدء")
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
                .frame(width: width, height: height)
                .coordinateSpace(name: "preview")
            }
            .aspectRatio(9 / 16, contentMode: .fit)
            .frame(maxHeight: 520)

            PhotosPicker(selection: $pickerItem, matching: .videos) {
                Label(
                    editor.sourceURL == nil ? "اختيار فيديو من المكتبة" : "اختيار فيديو آخر",
                    systemImage: "photo.on.rectangle.angled"
                )
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)

            if editor.sourceURL != nil {
                Text("المصدر: \(Int(editor.sourceSize.width))×\(Int(editor.sourceSize.height)) • \(Int(editor.sourceFPS.rounded()))fps • التصدير: 1080×1920 • \(editor.exportFPS)fps")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func isOverlayVisibleNow(_ overlay: TextOverlay) -> Bool {
        let relative = editor.currentTime - editor.trimStart
        let end = overlay.endTime > 0 ? overlay.endTime : editor.trimmedDuration
        return relative >= overlay.startTime - 0.05 && relative <= end + 0.05
    }

    private func dragGesture(for overlay: TextOverlay, width: CGFloat, height: CGFloat) -> some Gesture {
        DragGesture(coordinateSpace: .named("preview"))
            .onChanged { value in
                editor.selectedOverlayID = overlay.id
                let x = min(max(value.location.x / width, 0.05), 0.95)
                let y = min(max(value.location.y / height, 0.03), 0.97)
                if let index = editor.overlays.firstIndex(where: { $0.id == overlay.id }) {
                    editor.overlays[index].positionX = Double(x)
                    editor.overlays[index].positionY = Double(y)
                }
            }
    }

    private func sectionCard<Content: View>(
        _ title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func timeLabel(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var playbackControls: some View {
        sectionCard("المعاينة", systemImage: "play.rectangle") {
            HStack(spacing: 14) {
                Button {
                    editor.togglePlay()
                } label: {
                    Image(systemName: editor.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 40))
                }
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { min(max(editor.currentTime, editor.trimStart), editor.trimEnd) },
                            set: { editor.seek(to: $0) }
                        ),
                        in: editor.trimStart...max(editor.trimEnd, editor.trimStart + 0.1)
                    )
                    HStack {
                        Text(timeLabel(editor.currentTime - editor.trimStart))
                        Spacer()
                        Text(timeLabel(editor.trimmedDuration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
                }
            }
        }
    }

    private var trimSection: some View {
        sectionCard("القصّ", systemImage: "scissors") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("البداية")
                    Spacer()
                    Text(timeLabel(editor.trimStart)).monospacedDigit()
                }
                Slider(
                    value: Binding(
                        get: { editor.trimStart },
                        set: {
                            editor.trimStart = min($0, editor.trimEnd - 0.5)
                            editor.seek(to: editor.trimStart)
                        }
                    ),
                    in: 0...max(editor.duration - 0.5, 1)
                )
                HStack {
                    Text("النهاية")
                    Spacer()
                    Text(timeLabel(editor.trimEnd)).monospacedDigit()
                }
                Slider(
                    value: Binding(
                        get: { editor.trimEnd },
                        set: { editor.trimEnd = max($0, editor.trimStart + 0.5) }
                    ),
                    in: 0.5...max(editor.duration, 1.5)
                )
                Text("مدة المقطع بعد القصّ: \(timeLabel(editor.trimmedDuration))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var frameSection: some View {
        sectionCard("الإطار والمنطقة الآمنة", systemImage: "rectangle.portrait") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("وضع الإطار", selection: $editor.fillFrame) {
                    Text("ملء 9:16").tag(true)
                    Text("احتواء كامل").tag(false)
                }
                .pickerStyle(.segmented)
                Text(editor.fillFrame
                     ? "يُقصّ الفيديو لملء إطار تيك توك العمودي بدون أشرطة سوداء."
                     : "يظهر الفيديو كاملاً مع أشرطة سوداء عند الحاجة.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Toggle("إظهار دليل المنطقة الآمنة", isOn: $editor.showSafeArea)
                Text("أبعد النصوص عن الشريط الأيمن ومنطقة الوصف في الأسفل حتى لا تغطيها واجهة تيك توك.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var textsSection: some View {
        sectionCard("النصوص", systemImage: "textformat") {
            VStack(alignment: .leading, spacing: 12) {
                if editor.overlays.isEmpty {
                    Text("لا توجد نصوص بعد. أضف نصاً واسحبه على المعاينة لتغيير موضعه.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(editor.overlays) { overlay in
                        Button {
                            editor.selectedOverlayID = overlay.id
                        } label: {
                            HStack {
                                Text(overlay.text.isEmpty ? "(نص فارغ)" : overlay.text)
                                    .font(ArabicFonts.swiftUIFont(id: overlay.fontID, size: 18))
                                    .lineLimit(1)
                                Spacer()
                                if overlay.id == editor.selectedOverlayID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button {
                    editor.addOverlay()
                } label: {
                    Label("إضافة نص", systemImage: "plus.circle.fill")
                        .font(.headline)
                }
            }
        }
    }

    private var overlayEditorSection: some View {
        sectionCard("تحرير النص المحدد", systemImage: "pencil.and.outline") {
            if let overlay = editor.selectedOverlay {
                VStack(alignment: .leading, spacing: 16) {
                    TextField(
                        "اكتب النص هنا",
                        text: Binding(
                            get: { overlay.text },
                            set: { value in editor.updateSelected { $0.text = value } }
                        ),
                        axis: .vertical
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(ArabicFonts.swiftUIFont(id: overlay.fontID, size: 22))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("الخط").font(.subheadline.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(ArabicFonts.all) { font in
                                    Button {
                                        editor.updateSelected { $0.fontID = font.id }
                                    } label: {
                                        Text(font.displayName)
                                            .font(ArabicFonts.swiftUIFont(id: font.id, size: 22))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(
                                                overlay.fontID == font.id
                                                    ? Color.accentColor.opacity(0.18)
                                                    : Color(.tertiarySystemGroupedBackground)
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 12))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 12)
                                                    .stroke(
                                                        overlay.fontID == font.id ? Color.accentColor : Color.clear,
                                                        lineWidth: 1.5
                                                    )
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("حجم الخط").font(.subheadline.bold())
                            Spacer()
                            Text("\(Int(overlay.fontSize))").monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { overlay.fontSize },
                                set: { value in editor.updateSelected { $0.fontSize = value } }
                            ),
                            in: 36...150,
                            step: 2
                        )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("لون النص").font(.subheadline.bold())
                        HStack(spacing: 10) {
                            ForEach(textColorPalette, id: \.self) { hex in
                                Button {
                                    editor.updateSelected { $0.colorHex = hex }
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 34, height: 34)
                                        .overlay {
                                            Circle().stroke(
                                                overlay.colorHex == hex ? Color.accentColor : Color.secondary.opacity(0.4),
                                                lineWidth: overlay.colorHex == hex ? 3 : 1
                                            )
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("إطار النص").font(.subheadline.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(FrameStyle.allCases) { style in
                                    Button {
                                        editor.updateSelected { $0.frameStyle = style }
                                    } label: {
                                        Text(style.title)
                                            .font(.subheadline)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(
                                                overlay.frameStyle == style
                                                    ? Color.accentColor.opacity(0.18)
                                                    : Color(.tertiarySystemGroupedBackground)
                                            )
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("وقت الظهور والاختفاء").font(.subheadline.bold())
                        HStack {
                            Text("يظهر عند")
                            Spacer()
                            Text(timeLabel(overlay.startTime)).monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { overlay.startTime },
                                set: { value in editor.updateSelected { $0.startTime = value } }
                            ),
                            in: 0...max(editor.trimmedDuration, 0.1)
                        )
                        HStack {
                            Text("يختفي عند")
                            Spacer()
                            Text(overlay.endTime > 0 ? timeLabel(overlay.endTime) : "نهاية المقطع")
                                .monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { overlay.endTime > 0 ? overlay.endTime : editor.trimmedDuration },
                                set: { value in
                                    editor.updateSelected {
                                        $0.endTime = value >= editor.trimmedDuration - 0.05 ? 0 : value
                                    }
                                }
                            ),
                            in: 0...max(editor.trimmedDuration, 0.1)
                        )
                        Text("الأوقات محسوبة من بداية المقطع بعد القصّ. حرّك مؤشر المعاينة لرؤية النص في وقته.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Button(role: .destructive) {
                        editor.deleteSelected()
                    } label: {
                        Label("حذف هذا النص", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var exportSection: some View {
        sectionCard("التصدير", systemImage: "square.and.arrow.up") {
            VStack(alignment: .leading, spacing: 14) {
                Text("1080×1920 • \(editor.exportFPS)fps بمعدل إطارات المصدر • MP4 عالي الجودة • النصوص محروقة في الفيديو")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if editor.isExporting {
                    ProgressView(value: editor.exportProgress) {
                        Text("جارٍ التصدير… \(Int(editor.exportProgress * 100))٪")
                    }
                }

                Button {
                    Task { await editor.exportVideo() }
                } label: {
                    Label("تصدير بجودة عالية", systemImage: "wand.and.stars")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(editor.isExporting || editor.trimmedDuration <= 0)

                if let info = editor.exportedInfo {
                    Label("الملف المصدّر: \(info)", systemImage: "checkmark.seal.fill")
                        .font(.subheadline)
                        .foregroundStyle(.green)
                }

                if editor.exportedURL != nil {
                    HStack(spacing: 12) {
                        Button {
                            Task { await editor.saveExportedToPhotos() }
                        } label: {
                            Label("حفظ في الصور", systemImage: "photo.badge.plus")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showShareSheet = true
                        } label: {
                            Label("مشاركة / تيك توك", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }

    private var tipsSection: some View {
        sectionCard("رفع عالي الجودة على تيك توك", systemImage: "sparkles") {
            VStack(alignment: .leading, spacing: 8) {
                Text("تيك توك يعيد ترميز كل فيديو يُرفع إليه، ولا توجد مواصفات تمنع ذلك نهائياً. لكن التصدير الصحيح يقلّل فقد الجودة كثيراً:")
                bullet("صدّر 1080×1920 بمعدل إطارات المصدر نفسه حتى 60fps، ولا ترفع مقطع 30fps إلى 60.")
                bullet("عند النشر افتح More options وفعّل Allow high-quality uploads.")
                bullet("أوقف Data Saver من إعدادات تيك توك، وارفع على Wi-Fi قوي.")
                bullet("أبعد النصوص عن أيقونات اليمين ومنطقة الوصف في الأسفل.")
                Button("كل النصائح والمواصفات") { showTips = true }
                    .font(.subheadline.bold())
            }
            .font(.subheadline)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
            Text(text)
        }
    }
}

// MARK: - شاشة النصائح

struct TipsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("الحقيقة أولاً")
                        .font(.title3.bold())
                    Text("تيك توك يعيد ترميز كل مقطع يُرفع إليه مهما كانت مواصفاته، فلا يوجد ملف «لا يمسّه» تيك توك. الهدف من المواصفات التالية هو إعطاؤه أفضل مصدر ممكن حتى تكون إعادة الترميز بأقل ضرر على الجودة.")
                    Text("مواصفات التصدير في مونتاج")
                        .font(.title3.bold())
                    tip("الأبعاد: 1080×1920 بنسبة 9:16، وهي دقة العرض الكاملة على تيك توك.")
                    tip("الصيغة: MP4 بترميز H.264 عالي الجودة، وهو ما يفضّله تيك توك على HEVC عند الرفع من الآيفون.")
                    tip("الإطارات: ثابتة بمعدل المصدر حتى 60fps. تصوير 60fps يعطي حركة أنعم، ورفع معدل مقطع 30fps صناعياً لا يضيف جودة.")
                    tip("معدل البت: التصدير بأعلى جودة متاحة، بحدود 12–16 Mbps عند 60fps، حتى لا يخسر المقطع تفاصيله قبل وصوله لتيك توك.")
                    tip("الصوت: يبقى كما في المصدر، والأفضل أن يكون AAC بستيريو 48kHz.")
                    tip("الألوان: SDR بمعيار Rec.709. تجنّب تصوير HDR لمقاطع تيك توك لأنه يبهت أو يتغيّر بعد إعادة الترميز.")
                    Text("عند الرفع على تيك توك")
                        .font(.title3.bold())
                    tip("في شاشة النشر افتح More options وفعّل Allow high-quality uploads.")
                    tip("أوقف Data Saver من: الإعدادات والخصوصية ← تخزين البيانات، داخل تيك توك.")
                    tip("ارفع على Wi-Fi قوي، ولا ترفع من متصفح أو من تطبيق وسيط يضغط الفيديو.")
                    tip("لا تعيد رفع مقطع سبق تنزيله من تيك توك أو واتساب؛ ابدأ دائماً من الملف الأصلي.")
                    tip("المنطقة الآمنة: أبعد النصوص عن أيقونات اليمين والوصف في الأسفل، واستخدم دليل المنطقة الآمنة في المعاينة.")
                    RightsFooterView()
                }
                .padding(20)
            }
            .navigationTitle("نصائح الجودة العالية")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }
                }
            }
        }
    }

    private func tip(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(text)
        }
        .font(.subheadline)
    }
}
