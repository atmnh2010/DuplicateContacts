import SwiftUI
import AVFoundation
import PhotosUI
import Photos
import CoreText
import UIKit
import UniformTypeIdentifiers

// مونتاج 1.1: محرّر خفيف لمقاطع تيك توك بواجهة على أسلوب CapCut.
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
        ArabicFont(id: "TheYearofTheCamel-Regular", displayName: "عام الإبل", fileName: "TheYearofTheCamel-Regular.otf"),
        ArabicFont(id: "TheYearofTheCamel-Medium", displayName: "عام الإبل متوسط", fileName: "TheYearofTheCamel-Medium.otf"),
        ArabicFont(id: "TheYearofTheCamel-Bold", displayName: "عام الإبل ثقيل", fileName: "TheYearofTheCamel-Bold.otf"),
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
        let ext = (fileName as NSString).pathExtension
        // الخطوط قد تكون في مجلد Fonts داخل الحزمة أو في جذرها حسب طريقة النسخ.
        return Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Fonts")
            ?? Bundle.main.url(forResource: base, withExtension: ext)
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
    @Published var thumbnails: [UIImage] = []
    @Published var projectName: String = "مشروع جديد"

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
            thumbnails = []
            projectName = "مشروع جديد"
            setupPlayer(url: url)
            generateThumbnails(asset: asset)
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
            forInterval: CMTime(seconds: 0.05, preferredTimescale: 600),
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

    /// إغلاق المشروع والعودة لشاشة البداية، مع إزالة مراقب الوقت.
    func closeProject() {
        pause()
        if let observer = timeObserver, let player {
            player.removeTimeObserver(observer)
        }
        timeObserver = nil
        player = nil
        sourceURL = nil
        duration = 0
        trimStart = 0
        trimEnd = 0
        currentTime = 0
        overlays = []
        selectedOverlayID = nil
        thumbnails = []
        exportedURL = nil
        exportedInfo = nil
    }

    /// تنقّل سريع أثناء سحب الخط الزمني بتسامح بسيط حتى لا يتقطّع.
    func scrub(to seconds: Double) {
        let clamped = min(max(seconds, trimStart), max(trimEnd, trimStart))
        currentTime = clamped
        player?.seek(
            to: CMTime(seconds: clamped, preferredTimescale: 600),
            toleranceBefore: CMTime(seconds: 0.1, preferredTimescale: 600),
            toleranceAfter: CMTime(seconds: 0.1, preferredTimescale: 600)
        )
    }

    /// صور مصغّرة لشريط الفيديو في الخط الزمني، تُولّد في الخلفية.
    private func generateThumbnails(asset: AVURLAsset) {
        let total = duration
        guard total > 0 else { return }
        let count = min(max(Int(total / 2), 6), 14)
        let times: [NSValue] = (0..<count).map { index in
            let seconds = total * (Double(index) + 0.5) / Double(count)
            return NSValue(time: CMTime(seconds: seconds, preferredTimescale: 600))
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        let lock = NSLock()
        var collected: [Int: UIImage] = [:]
        var finished = 0
        generator.generateCGImagesAsynchronously(forTimes: times) { [weak self] requested, image, _, _, _ in
            let seconds = requested.seconds
            let index = min(max(Int(seconds / total * Double(count)), 0), count - 1)
            lock.lock()
            if let image {
                collected[index] = UIImage(cgImage: image)
            }
            finished += 1
            let done = finished >= count
            let snapshot = collected
            lock.unlock()
            if done {
                Task { @MainActor in
                    self?.thumbnails = (0..<count).compactMap { snapshot[$0] }
                }
            }
        }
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
            instruction.backgroundColor = UIColor.black.cgColor

            let videoComposition = AVMutableVideoComposition()
            videoComposition.renderSize = renderSize
            videoComposition.renderScale = 1
            videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(exportFPS))
            videoComposition.instructions = [instruction]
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
                        .stroke(Color(red: 0.0, green: 0.85, blue: 0.90), lineWidth: 2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .contentShape(Rectangle())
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

// MARK: - ألوان الواجهة (أسلوب CapCut)

enum CC {
    static let accent = Color(red: 0.0, green: 0.85, blue: 0.90) // سماوي/فيروزي
    static let editorBG = Color.black
    static let panelBG = Color(white: 0.10)
    static let chipBG = Color(white: 0.17)
    static let trackBG = Color(white: 0.14)
    static let dimText = Color(white: 0.62)
}

// MARK: - الجذر: شاشة بداية أو محرر

struct ContentView: View {
    @StateObject private var editor = EditorState()
    @AppStorage("appearanceMode") private var appearanceMode = "system"
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false

    private var preferredScheme: ColorScheme? {
        switch appearanceMode {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    var body: some View {
        Group {
            if editor.sourceURL != nil {
                EditorView(editor: editor)
                    .preferredColorScheme(.dark)
            } else {
                HomeView(
                    isLoading: editor.isLoading,
                    onNewProject: { showPicker = true }
                )
                .preferredColorScheme(preferredScheme)
            }
        }
        .tint(CC.accent)
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .videos)
        .onChange(of: pickerItem) { newItem in
            guard let newItem else { return }
            pickerItem = nil
            Task {
                if let movie = try? await newItem.loadTransferable(type: PickedMovie.self) {
                    await editor.load(url: movie.url)
                } else {
                    editor.errorMessage = "تعذّر تحميل الفيديو المختار من المكتبة."
                }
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
}

// MARK: - شاشة البداية

struct HomeView: View {
    let isLoading: Bool
    let onNewProject: () -> Void
    @State private var showTips = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                AppearanceToggleButton()
                    .font(.title3)
                Spacer()
                Button {
                    showTips = true
                } label: {
                    Image(systemName: "lightbulb")
                        .font(.title3)
                }
                .accessibilityLabel("نصائح الجودة العالية")
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)

            Spacer()

            VStack(spacing: 10) {
                Image(systemName: "film.stack.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(CC.accent)
                Text("مونتاج")
                    .font(.system(size: 40, weight: .bold))
                Text("قصّ مقطعك، اكتب عليه بخطوط عربية جميلة،\nوصدّره بجودة عالية لتيك توك")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button(action: onNewProject) {
                HStack(spacing: 10) {
                    if isLoading {
                        ProgressView().tint(.black)
                        Text("جارٍ تحميل الفيديو…")
                    } else {
                        Image(systemName: "plus")
                            .font(.headline.bold())
                        Text("مشروع جديد")
                    }
                }
                .font(.title3.bold())
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(CC.accent)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .disabled(isLoading)
            .padding(.horizontal, 24)
            .padding(.top, 36)

            Button {
                showTips = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(CC.accent)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("جودة عالية على تيك توك")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("1080×1920 • حتى 60fps • فعّل Allow high-quality uploads عند النشر")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.left")
                        .foregroundStyle(.secondary)
                        .font(.footnote.bold())
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.top, 16)

            Spacer()
            RightsFooterView()
        }
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $showTips) {
            TipsView()
        }
    }
}

// MARK: - المحرر (أسلوب CapCut)

enum EditorPanel: Equatable {
    case none, trim, text, format, quality
}

enum TextTab: Equatable {
    case font, frame, color, adjust
}

struct EditorView: View {
    @ObservedObject var editor: EditorState
    @State private var panel: EditorPanel = .none
    @State private var textTab: TextTab = .font
    @State private var showExport = false
    @State private var showTips = false
    @State private var showCloseConfirm = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            previewArea
            playbackBar
            TimelineView(editor: editor) { overlayID in
                editor.selectedOverlayID = overlayID
                panel = .text
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            bottomArea
        }
        .background(CC.editorBG)
        .foregroundStyle(.white)
        .sheet(isPresented: $showExport) {
            ExportSheet(editor: editor)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showTips) {
            TipsView()
        }
        .confirmationDialog("إغلاق المشروع؟", isPresented: $showCloseConfirm) {
            Button("إغلاق المشروع", role: .destructive) {
                editor.closeProject()
            }
            Button("متابعة التحرير", role: .cancel) {}
        } message: {
            Text("لن يُحفظ التحرير الحالي.")
        }
    }

    // MARK: الشريط العلوي

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                editor.pause()
                showCloseConfirm = true
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("إغلاق المشروع")

            VStack(alignment: .leading, spacing: 1) {
                TextField("اسم المشروع", text: $editor.projectName)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .submitLabel(.done)
                Text("1080×1920 • \(editor.exportFPS)fps")
                    .font(.caption2)
                    .foregroundStyle(CC.dimText)
            }

            Spacer()

            Button {
                editor.pause()
                showExport = true
            } label: {
                Text("تصدير")
                    .font(.headline.bold())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 9)
                    .background(CC.accent)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: المعاينة

    private var previewArea: some View {
        GeometryReader { geo in
            let maxW = geo.size.width - 24
            let maxH = geo.size.height - 12
            let width = min(maxW, maxH * 9 / 16)
            let height = width * 16 / 9
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(white: 0.07))
                if let player = editor.player {
                    PlayerLayerView(player: player, fillFrame: editor.fillFrame)
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    ForEach(editor.overlays) { overlay in
                        if isOverlayVisibleNow(overlay) || overlay.id == editor.selectedOverlayID {
                            OverlayTextView(
                                overlay: overlay,
                                previewWidth: width,
                                isSelected: overlay.id == editor.selectedOverlayID
                            )
                            .opacity(isOverlayVisibleNow(overlay) ? 1 : 0.45)
                            .position(
                                x: CGFloat(overlay.positionX) * width,
                                y: CGFloat(overlay.positionY) * height
                            )
                            .gesture(dragGesture(for: overlay, width: width, height: height))
                            .onTapGesture {
                                editor.selectedOverlayID = overlay.id
                                panel = .text
                            }
                        }
                    }
                    if editor.showSafeArea {
                        SafeAreaGuideView()
                            .frame(width: width, height: height)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .frame(width: width, height: height)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color(white: 0.25), lineWidth: 1)
            }
            .environment(\.layoutDirection, .leftToRight)
            .coordinateSpace(name: "preview")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
    }

    private func isOverlayVisibleNow(_ overlay: TextOverlay) -> Bool {
        let relative = editor.currentTime - editor.trimStart
        let end = overlay.endTime > 0 ? overlay.endTime : editor.trimmedDuration
        return relative >= overlay.startTime - 0.05 && relative <= end + 0.05
    }

    private func dragGesture(for overlay: TextOverlay, width: CGFloat, height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("preview"))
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

    // MARK: شريط التشغيل

    private var playbackBar: some View {
        HStack(spacing: 18) {
            Text(timeLabel(editor.currentTime - editor.trimStart))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.white)
            Button {
                editor.togglePlay()
            } label: {
                Image(systemName: editor.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 44, height: 36)
            }
            .accessibilityLabel(editor.isPlaying ? "إيقاف" : "تشغيل")
            Text(timeLabel(editor.trimmedDuration))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(CC.dimText)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.vertical, 6)
    }

    func timeLabel(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: المنطقة السفلية: شريط أدوات أو لوحة

    @ViewBuilder
    private var bottomArea: some View {
        if panel == .none {
            toolbar
        } else {
            panelContainer
        }
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            toolButton("قصّ", icon: "scissors") { panel = .trim }
            toolButton("نص", icon: "textformat") {
                if editor.selectedOverlayID == nil, let first = editor.overlays.first {
                    editor.selectedOverlayID = first.id
                }
                panel = .text
            }
            toolButton("تنسيق", icon: "rectangle.portrait") { panel = .format }
            toolButton("جودة", icon: "sparkles") { panel = .quality }
        }
        .padding(.vertical, 10)
        .background(CC.panelBG)
    }

    private func toolButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.title3)
                Text(title)
                    .font(.caption)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var panelContainer: some View {
        VStack(spacing: 0) {
            HStack {
                Text(panelTitle)
                    .font(.subheadline.bold())
                Spacer()
                Button {
                    panel = .none
                } label: {
                    Image(systemName: "checkmark")
                        .font(.headline.bold())
                        .foregroundStyle(.black)
                        .frame(width: 34, height: 34)
                        .background(CC.accent)
                        .clipShape(Circle())
                }
                .accessibilityLabel("تأكيد وإغلاق اللوحة")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Group {
                switch panel {
                case .trim: trimPanel
                case .text: textPanel
                case .format: formatPanel
                case .quality: qualityPanel
                case .none: EmptyView()
                }
            }
            .frame(height: 196)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .background(CC.panelBG)
    }

    private var panelTitle: String {
        switch panel {
        case .trim: return "القصّ"
        case .text: return "النص"
        case .format: return "التنسيق"
        case .quality: return "الجودة"
        case .none: return ""
        }
    }

    // MARK: لوحة القصّ

    private var trimPanel: some View {
        VStack(spacing: 16) {
            sliderRow(
                title: "البداية",
                valueText: timeLabel(editor.trimStart),
                value: Binding(
                    get: { editor.trimStart },
                    set: {
                        editor.trimStart = min($0, editor.trimEnd - 0.5)
                        editor.scrub(to: editor.trimStart)
                    }
                ),
                range: 0...max(editor.duration - 0.5, 1)
            )
            sliderRow(
                title: "النهاية",
                valueText: timeLabel(editor.trimEnd),
                value: Binding(
                    get: { editor.trimEnd },
                    set: { editor.trimEnd = max($0, editor.trimStart + 0.5) }
                ),
                range: 0.5...max(editor.duration, 1.5)
            )
            Text("مدة المقطع بعد القصّ: \(timeLabel(editor.trimmedDuration)) — المنطقة المظللة في الخط الزمني خارج القصّ")
                .font(.footnote)
                .foregroundStyle(CC.dimText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
        }
        .padding(.top, 8)
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(valueText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(CC.accent)
            }
            Slider(value: value, in: range)
                .tint(CC.accent)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    // MARK: لوحة التنسيق

    private var formatPanel: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                formatOption(title: "ملء 9:16", icon: "rectangle.portrait.fill", selected: editor.fillFrame) {
                    editor.fillFrame = true
                }
                formatOption(title: "احتواء كامل", icon: "rectangle.portrait", selected: !editor.fillFrame) {
                    editor.fillFrame = false
                }
            }
            Text(editor.fillFrame
                 ? "يُقصّ الفيديو لملء إطار تيك توك العمودي بدون أشرطة سوداء."
                 : "يظهر الفيديو كاملاً مع أشرطة سوداء عند الحاجة.")
                .font(.footnote)
                .foregroundStyle(CC.dimText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("دليل المنطقة الآمنة", isOn: $editor.showSafeArea)
                .tint(CC.accent)
            Text("أبعد النصوص عن أيقونات اليمين ومنطقة الوصف في الأسفل.")
                .font(.footnote)
                .foregroundStyle(CC.dimText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
        }
        .padding(.top, 6)
    }

    private func formatOption(
        title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title).font(.subheadline.bold())
            }
            .foregroundStyle(selected ? .black : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(selected ? CC.accent : CC.chipBG)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: لوحة الجودة

    private var qualityPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            qualityRow("الأبعاد", "1080×1920 (9:16)")
            qualityRow("الإطارات", "\(editor.exportFPS)fps بمعدل المصدر")
            qualityRow("الصيغة", "MP4 عالي الجودة، ألوان SDR")
            Text("عند النشر: More options ← فعّل Allow high-quality uploads، وأوقف Data Saver، وارفع على Wi-Fi.")
                .font(.footnote)
                .foregroundStyle(CC.dimText)
            Button("كل النصائح والمواصفات") { showTips = true }
                .font(.subheadline.bold())
                .foregroundStyle(CC.accent)
            Spacer()
        }
        .padding(.top, 6)
    }

    private func qualityRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(CC.dimText)
            Spacer()
            Text(value).bold()
        }
        .font(.subheadline)
    }

    // MARK: لوحة النص

    private var textPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    editor.addOverlay()
                    textTab = .font
                } label: {
                    Label("إضافة نص", systemImage: "plus")
                        .font(.subheadline.bold())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(CC.accent)
                        .clipShape(Capsule())
                }
                if let overlay = editor.selectedOverlay {
                    TextField(
                        "اكتب النص هنا",
                        text: Binding(
                            get: { overlay.text },
                            set: { value in editor.updateSelected { $0.text = value } }
                        )
                    )
                    .font(ArabicFonts.swiftUIFont(id: overlay.fontID, size: 19))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(CC.chipBG)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .submitLabel(.done)
                    Button(role: .destructive) {
                        editor.deleteSelected()
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("حذف النص المحدد")
                } else {
                    Text("أضف نصاً ثم اسحبه على المعاينة لتغيير موضعه")
                        .font(.footnote)
                        .foregroundStyle(CC.dimText)
                    Spacer()
                }
            }

            if editor.selectedOverlay != nil {
                HStack(spacing: 6) {
                    textTabButton("الخط", tab: .font)
                    textTabButton("الإطار", tab: .frame)
                    textTabButton("اللون", tab: .color)
                    textTabButton("الحجم والوقت", tab: .adjust)
                }
                Group {
                    switch textTab {
                    case .font: fontTab
                    case .frame: frameTab
                    case .color: colorTab
                    case .adjust: adjustTab
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
    }

    private func textTabButton(_ title: String, tab: TextTab) -> some View {
        Button {
            textTab = tab
        } label: {
            Text(title)
                .font(.footnote.bold())
                .foregroundStyle(textTab == tab ? .black : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(textTab == tab ? CC.accent : CC.chipBG)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var fontTab: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ArabicFonts.all) { font in
                    let selected = editor.selectedOverlay?.fontID == font.id
                    Button {
                        editor.updateSelected { $0.fontID = font.id }
                    } label: {
                        VStack(spacing: 2) {
                            Text("أبجد")
                                .font(ArabicFonts.swiftUIFont(id: font.id, size: 26))
                            Text(font.displayName)
                                .font(.caption2)
                                .foregroundStyle(CC.dimText)
                        }
                        .foregroundStyle(.white)
                        .frame(width: 84, height: 74)
                        .background(selected ? CC.accent.opacity(0.22) : CC.chipBG)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(selected ? CC.accent : Color.clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var frameTab: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(FrameStyle.allCases) { style in
                    let selected = editor.selectedOverlay?.frameStyle == style
                    Button {
                        editor.updateSelected { $0.frameStyle = style }
                    } label: {
                        VStack(spacing: 6) {
                            frameSample(style)
                            Text(style.title)
                                .font(.caption2)
                                .foregroundStyle(CC.dimText)
                                .lineLimit(1)
                        }
                        .frame(width: 84, height: 74)
                        .background(selected ? CC.accent.opacity(0.22) : CC.chipBG)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(selected ? CC.accent : Color.clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func frameSample(_ style: FrameStyle) -> some View {
        let label = Text("نص")
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        switch style {
        case .none:
            label
        case .translucent:
            label.background(Color.black.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        case .solid:
            label.background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8).stroke(Color(white: 0.4), lineWidth: 1)
                }
        case .border:
            label.overlay {
                RoundedRectangle(cornerRadius: 8).stroke(CC.accent, lineWidth: 2)
            }
        case .shadow:
            label.shadow(color: .black, radius: 4, y: 2)
        case .bottomBar:
            label.frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.55))
        }
    }

    private var colorTab: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(textColorPalette, id: \.self) { hex in
                    let selected = editor.selectedOverlay?.colorHex == hex
                    Button {
                        editor.updateSelected { $0.colorHex = hex }
                    } label: {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 44, height: 44)
                            .overlay {
                                Circle().stroke(
                                    selected ? CC.accent : Color(white: 0.4),
                                    lineWidth: selected ? 3 : 1
                                )
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 2)
        }
    }

    private var adjustTab: some View {
        Group {
            if let overlay = editor.selectedOverlay {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        sliderRow(
                            title: "حجم الخط",
                            valueText: "\(Int(overlay.fontSize))",
                            value: Binding(
                                get: { overlay.fontSize },
                                set: { value in editor.updateSelected { $0.fontSize = value } }
                            ),
                            range: 36...150
                        )
                        sliderRow(
                            title: "يظهر عند",
                            valueText: timeLabel(overlay.startTime),
                            value: Binding(
                                get: { overlay.startTime },
                                set: { value in editor.updateSelected { $0.startTime = value } }
                            ),
                            range: 0...max(editor.trimmedDuration, 0.1)
                        )
                        sliderRow(
                            title: "يختفي عند",
                            valueText: overlay.endTime > 0 ? timeLabel(overlay.endTime) : "نهاية المقطع",
                            value: Binding(
                                get: { overlay.endTime > 0 ? overlay.endTime : editor.trimmedDuration },
                                set: { value in
                                    editor.updateSelected {
                                        $0.endTime = value >= editor.trimmedDuration - 0.05 ? 0 : value
                                    }
                                }
                            ),
                            range: 0...max(editor.trimmedDuration, 0.1)
                        )
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

// MARK: - الخط الزمني (Timeline على أسلوب CapCut، اتجاهه LTR داخلياً)

struct TimelineView: View {
    @ObservedObject var editor: EditorState
    let onSelectOverlay: (UUID) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let total = max(editor.duration, 0.1)
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    ruler(width: width, total: total)
                    videoTrack(width: width, total: total)
                    textTrack(width: width, total: total)
                }
                playhead(width: width, total: total)
            }
        }
        .frame(height: 108)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func x(_ seconds: Double, width: CGFloat, total: Double) -> CGFloat {
        CGFloat(min(max(seconds / total, 0), 1)) * width
    }

    // مسطرة الثواني
    private func ruler(width: CGFloat, total: Double) -> some View {
        let step = rulerStep(total: total)
        let ticks = Array(stride(from: 0.0, through: total, by: step))
        return ZStack(alignment: .topLeading) {
            ForEach(ticks, id: \.self) { second in
                VStack(spacing: 1) {
                    Text("\(Int(second))s")
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(CC.dimText)
                    Rectangle()
                        .fill(Color(white: 0.35))
                        .frame(width: 1, height: 5)
                }
                .offset(x: min(x(second, width: width, total: total), width - 18))
            }
        }
        .frame(width: width, height: 20, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(scrubGesture(width: width, total: total))
    }

    private func rulerStep(total: Double) -> Double {
        switch total {
        case ..<15: return 1
        case ..<40: return 5
        case ..<120: return 10
        default: return 30
        }
    }

    // شريط الفيديو بالصور المصغّرة ومنطقة القصّ
    private func videoTrack(width: CGFloat, total: Double) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                if editor.thumbnails.isEmpty {
                    Rectangle().fill(CC.trackBG)
                } else {
                    ForEach(Array(editor.thumbnails.enumerated()), id: \.offset) { _, image in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: width / CGFloat(editor.thumbnails.count), height: 44)
                            .clipped()
                    }
                }
            }
            .frame(width: width, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            // تعتيم ما قبل بداية القصّ وما بعد نهايته
            Rectangle()
                .fill(Color.black.opacity(0.65))
                .frame(width: x(editor.trimStart, width: width, total: total), height: 44)
            Rectangle()
                .fill(Color.black.opacity(0.65))
                .frame(width: max(width - x(editor.trimEnd, width: width, total: total), 0), height: 44)
                .offset(x: x(editor.trimEnd, width: width, total: total))

            // إطار منطقة القصّ
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.yellow, lineWidth: 2)
                .frame(
                    width: max(x(editor.trimEnd, width: width, total: total)
                               - x(editor.trimStart, width: width, total: total), 4),
                    height: 44
                )
                .offset(x: x(editor.trimStart, width: width, total: total))
        }
        .frame(width: width, height: 44, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(scrubGesture(width: width, total: total))
    }

    // مسار النصوص: شريحة لكل نص في موضع توقيته
    private func textTrack(width: CGFloat, total: Double) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(CC.trackBG.opacity(0.55))
                .frame(width: width, height: 30)
            if editor.overlays.isEmpty {
                Text("مسار النصوص")
                    .font(.caption2)
                    .foregroundStyle(CC.dimText)
                    .frame(width: width, height: 30)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            ForEach(editor.overlays) { overlay in
                let start = editor.trimStart + overlay.startTime
                let end = editor.trimStart + (overlay.endTime > 0 ? overlay.endTime : editor.trimmedDuration)
                let chipX = x(start, width: width, total: total)
                let chipW = max(x(end, width: width, total: total) - chipX, 34)
                let selected = overlay.id == editor.selectedOverlayID
                Text(overlay.text.isEmpty ? "نص" : overlay.text)
                    .font(ArabicFonts.swiftUIFont(id: overlay.fontID, size: 13))
                    .foregroundStyle(selected ? .black : .white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(width: chipW, height: 26)
                    .background(selected ? CC.accent : Color(red: 0.15, green: 0.45, blue: 0.50))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .offset(x: min(chipX, max(width - chipW, 0)), y: 2)
                    .onTapGesture {
                        onSelectOverlay(overlay.id)
                        editor.scrub(to: min(max(start, editor.trimStart), editor.trimEnd))
                    }
            }
        }
        .frame(width: width, height: 30, alignment: .topLeading)
    }

    // مؤشر التشغيل
    private func playhead(width: CGFloat, total: Double) -> some View {
        let px = x(editor.currentTime, width: width, total: total)
        return ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.white)
                .frame(width: 2, height: 108)
            Circle()
                .fill(Color.white)
                .frame(width: 10, height: 10)
                .offset(y: -2)
        }
        .frame(width: 12, height: 108)
        .offset(x: px - 6)
        .allowsHitTesting(false)
    }

    private func scrubGesture(width: CGFloat, total: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let fraction = min(max(value.location.x / width, 0), 1)
                editor.scrub(to: Double(fraction) * total)
            }
    }
}

// MARK: - ورقة التصدير

struct ExportSheet: View {
    @ObservedObject var editor: EditorState
    @Environment(\.dismiss) private var dismiss
    @State private var showShareSheet = false

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("التصدير")
                    .font(.title3.bold())
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(CC.dimText)
                }
                .disabled(editor.isExporting)
            }

            VStack(spacing: 8) {
                specRow("الأبعاد", "1080×1920 (9:16)")
                specRow("الإطارات", "\(editor.exportFPS)fps بمعدل المصدر")
                specRow("الصيغة", "MP4 عالي الجودة • ألوان SDR")
                specRow("المدة", "\(Int(editor.trimmedDuration.rounded())) ثانية")
            }
            .padding(16)
            .background(CC.panelBG)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if editor.isExporting {
                VStack(spacing: 10) {
                    ProgressView(value: editor.exportProgress)
                        .tint(CC.accent)
                    Text("جارٍ التصدير… \(Int(editor.exportProgress * 100))٪")
                        .font(.subheadline)
                        .foregroundStyle(CC.dimText)
                }
                .padding(.vertical, 8)
            } else if editor.exportedURL != nil {
                VStack(spacing: 12) {
                    Label("تم التصدير بنجاح", systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                    if let info = editor.exportedInfo {
                        Text(info)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(CC.dimText)
                    }
                    HStack(spacing: 12) {
                        Button {
                            Task { await editor.saveExportedToPhotos() }
                        } label: {
                            Label("حفظ في الصور", systemImage: "photo.badge.plus")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(CC.chipBG)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        Button {
                            showShareSheet = true
                        } label: {
                            Label("مشاركة / تيك توك", systemImage: "square.and.arrow.up")
                                .font(.headline.bold())
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(CC.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    Button("إعادة التصدير") {
                        Task { await editor.exportVideo() }
                    }
                    .font(.subheadline)
                    .foregroundStyle(CC.dimText)
                }
            } else {
                Button {
                    Task { await editor.exportVideo() }
                } label: {
                    Label("بدء التصدير بجودة عالية", systemImage: "wand.and.stars")
                        .font(.headline.bold())
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(CC.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(editor.trimmedDuration <= 0)
            }

            Text("عند النشر على تيك توك: افتح More options وفعّل Allow high-quality uploads، وأوقف Data Saver، وارفع على Wi-Fi قوي.")
                .font(.footnote)
                .foregroundStyle(CC.dimText)
                .multilineTextAlignment(.center)

            Spacer()
            RightsFooterView()
        }
        .padding(20)
        .background(Color.black)
        .foregroundStyle(.white)
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showShareSheet) {
            if let url = editor.exportedURL {
                ShareSheet(items: [url])
            }
        }
    }

    private func specRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(CC.dimText)
            Spacer()
            Text(value).bold()
        }
        .font(.subheadline)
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
