import SwiftUI
import AppKit
import QuartzCore
import AVFoundation
import AVKit
import Combine
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers
import AudioToolbox

// MARK: - Helpers & Theme

nonisolated struct SendableBox<T>: @unchecked Sendable {
    let value: T
}

nonisolated enum ImageThumbnailLoader {
    static func loadCGImage(from url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

private extension Color {
    static let iosYellow = Color(red: 1.0, green: 0.84, blue: 0.04)
    static let iosRed = Color(red: 1.0, green: 0.23, blue: 0.19)
}

// MARK: - Adaptive Liquid Glass (macOS 26 Tahoe+)

private var usesLiquidGlass: Bool {
    if #available(macOS 26.0, *) { return true }
    return false
}

enum AdaptiveGlassShape {
    case capsule
    case circle
    case roundedRect(CGFloat)
}

struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            if let spacing {
                GlassEffectContainer(spacing: spacing, content: content)
            } else {
                GlassEffectContainer(content: content)
            }
        } else {
            content()
        }
    }
}

extension View {
    @ViewBuilder
    func adaptiveGlass(
        shape: AdaptiveGlassShape = .capsule,
        tint: Color? = nil,
        interactive: Bool = false,
        clear: Bool = false,
        fallbackFill: Color = Color.white.opacity(0.12),
        fallbackStroke: Color = .clear,
        fallbackStrokeWidth: CGFloat = 1
    ) -> some View {
        if #available(macOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            let tinted: Glass = tint.map { base.tint($0) } ?? base
            let glass: Glass = interactive ? tinted.interactive() : tinted
            switch shape {
            case .capsule:
                self.glassEffect(glass, in: Capsule())
            case .circle:
                self.glassEffect(glass, in: Circle())
            case .roundedRect(let radius):
                self.glassEffect(glass, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        } else {
            switch shape {
            case .capsule:
                self
                    .background(fallbackFill, in: Capsule())
                    .overlay(Capsule().stroke(fallbackStroke, lineWidth: fallbackStrokeWidth))
            case .circle:
                self
                    .background(fallbackFill, in: Circle())
                    .overlay(Circle().stroke(fallbackStroke, lineWidth: fallbackStrokeWidth))
            case .roundedRect(let radius):
                let rect = RoundedRectangle(cornerRadius: radius, style: .continuous)
                self
                    .background(fallbackFill, in: rect)
                    .overlay(rect.stroke(fallbackStroke, lineWidth: fallbackStrokeWidth))
            }
        }
    }

    @ViewBuilder
    func adaptiveProminentButtonStyle(tint: Color = .iosYellow) -> some View {
        if #available(macOS 26.0, *) {
            self
                .buttonStyle(.glassProminent)
                .tint(tint)
                .foregroundStyle(.black)
        } else {
            self
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .foregroundStyle(.black)
        }
    }
}

// MARK: - Localization

nonisolated enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case turkish
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("Sistem", "System")
        case .turkish: return "Türkçe"
        case .english: return "English"
        }
    }

    var isEnglish: Bool {
        switch self {
        case .turkish: return false
        case .english: return true
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "tr"
            return !preferred.hasPrefix("tr")
        }
    }

    var localeIdentifier: String {
        isEnglish ? "en_US" : "tr_TR"
    }

    nonisolated(unsafe) static var current: AppLanguage = {
        let raw = UserDefaults.standard.string(forKey: "macamera.appLanguage") ?? ""
        return AppLanguage(rawValue: raw) ?? .system
    }()
}

nonisolated func L(_ tr: String, _ en: String) -> String {
    AppLanguage.current.isEnglish ? en : tr
}

// MARK: - Models & Preferences

nonisolated enum CaptureMode: String, CaseIterable, Identifiable, Sendable {
    case photo
    case video

    var id: String { rawValue }
    var title: String {
        switch self {
        case .photo: return L("FOTOĞRAF", "PHOTO")
        case .video: return L("VİDEO", "VIDEO")
        }
    }
}

nonisolated enum CameraFilter: String, CaseIterable, Identifiable, Sendable {
    case none
    case mono
    case noir
    case chrome
    case fade
    case instant
    case process
    case transfer
    case sepia

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return L("Doğal", "Original")
        case .mono: return "Mono"
        case .noir: return "Noir"
        case .chrome: return L("Canlı", "Vivid")
        case .fade: return L("Soluk", "Fade")
        case .instant: return L("Anlık", "Instant")
        case .process: return L("Proses", "Process")
        case .transfer: return L("Sıcak", "Warm")
        case .sepia: return L("Sepya", "Sepia")
        }
    }

    var previewSaturation: Double {
        switch self {
        case .mono, .noir: return 0.0
        case .chrome: return 1.25
        case .fade: return 0.65
        case .sepia: return 0.35
        default: return 1.0
        }
    }

    var previewContrastBonus: Double {
        switch self {
        case .noir: return 1.25
        case .chrome: return 1.1
        case .fade: return 0.88
        default: return 1.0
        }
    }

    var previewTintColor: Color {
        switch self {
        case .sepia: return Color(red: 1.0, green: 0.90, blue: 0.72)
        case .transfer, .instant: return Color(red: 1.0, green: 0.95, blue: 0.86)
        case .process: return Color(red: 0.90, green: 0.97, blue: 1.0)
        default: return .white
        }
    }
}

nonisolated enum GridMode: String, CaseIterable, Identifiable, Sendable {
    case none
    case thirds
    case golden
    case crosshair

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return L("Kapalı", "Off")
        case .thirds: return L("Üçler (3×3)", "Thirds (3×3)")
        case .golden: return L("Altın Oran", "Golden Ratio")
        case .crosshair: return L("Merkez Artı", "Crosshair")
        }
    }

    var next: GridMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

nonisolated enum AspectRatioOption: String, CaseIterable, Identifiable, Sendable {
    case original
    case ratio4x3
    case ratio16x9
    case square

    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return L("Doğal", "Original")
        case .ratio4x3: return "4:3"
        case .ratio16x9: return "16:9"
        case .square: return "1:1"
        }
    }

    var value: CGFloat? {
        switch self {
        case .original: return nil
        case .ratio4x3: return 4.0 / 3.0
        case .ratio16x9: return 16.0 / 9.0
        case .square: return 1.0
        }
    }
}

nonisolated enum PhotoFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg
    case heic
    case png

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .png: return "png"
        }
    }
}

nonisolated enum VideoQuality: String, CaseIterable, Identifiable, Sendable {
    case hd720
    case hd1080
    case max

    var id: String { rawValue }
    var title: String {
        switch self {
        case .hd720: return "720p"
        case .hd1080: return "1080p"
        case .max: return L("Maks", "Max")
        }
    }

    var shortBadge: String {
        switch self {
        case .hd720: return "HD 720"
        case .hd1080: return "HD 1080"
        case .max: return L("MAKS", "MAX")
        }
    }

    var preset: AVCaptureSession.Preset {
        switch self {
        case .hd720: return .hd1280x720
        case .hd1080: return .hd1920x1080
        case .max: return .high
        }
    }
}

nonisolated struct MediaDeviceInfo: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
}

nonisolated struct ProcessingSettings: Equatable, Sendable {
    var isMirrored: Bool = true
    var mirrorCapturedOutput: Bool = true
    var flipVertical: Bool = false
    var rotationDegrees: Int = 0
    var aspectRatio: AspectRatioOption = .original
    var zoomFactor: Double = 1.0
    var filter: CameraFilter = .none
    var exposure: Double = 0.0
    var contrast: Double = 1.0
    var saturation: Double = 1.0
    var warmth: Double = 0.0
}

nonisolated struct PhotoEditSettings: Equatable, Sendable {
    var filter: CameraFilter = .none
    var exposure: Double = 0.0
    var contrast: Double = 1.0
    var saturation: Double = 1.0
    var warmth: Double = 0.0
    var vignette: Double = 0.0
    var sharpness: Double = 0.0
    var mirrorHorizontal: Bool = false
    var flipVertical: Bool = false
    var rotationDegrees: Int = 0
    var aspectRatio: AspectRatioOption = .original
}

nonisolated struct VideoEditSettings: Equatable, Sendable {
    var trimStart: Double = 0.0
    var trimEnd: Double = 0.0
    var muteAudio: Bool = false
    var filter: CameraFilter = .none
    var exposure: Double = 0.0
    var contrast: Double = 1.0
    var saturation: Double = 1.0
    var warmth: Double = 0.0
    var mirrorHorizontal: Bool = false
    var flipVertical: Bool = false
    var rotationDegrees: Int = 0

    var needsVisualProcessing: Bool {
        filter != .none ||
        abs(exposure) > 0.01 ||
        abs(contrast - 1.0) > 0.01 ||
        abs(saturation - 1.0) > 0.01 ||
        abs(warmth) > 0.01 ||
        mirrorHorizontal ||
        flipVertical ||
        (rotationDegrees % 360 != 0)
    }
}

nonisolated struct CapturedMediaItem: Identifiable, Equatable, Hashable, Sendable {
    let id: URL
    let url: URL
    let isVideo: Bool
    let date: Date
    let fileSize: Int64

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

enum GalleryFilter: String, CaseIterable, Identifiable {
    case all
    case photos
    case videos

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return L("Tümü", "All")
        case .photos: return L("Fotoğraflar", "Photos")
        case .videos: return L("Videolar", "Videos")
        }
    }
}

// MARK: - Preview Layer Bridge

@MainActor
final class PreviewSurface {
    weak var layer: CALayer?

    func display(_ image: CGImage) {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }
}

struct LivePreviewView: NSViewRepresentable {
    let surface: PreviewSurface

    func makeNSView(context: Context) -> PreviewNSView {
        let view = PreviewNSView()
        surface.layer = view.imageLayer
        return view
    }

    func updateNSView(_ nsView: PreviewNSView, context: Context) {
        surface.layer = nsView.imageLayer
    }
}

final class PreviewNSView: NSView {
    let imageLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let rootLayer = CALayer()
        rootLayer.backgroundColor = NSColor.black.cgColor
        layer = rootLayer
        wantsLayer = true

        imageLayer.contentsGravity = .resizeAspect
        imageLayer.backgroundColor = NSColor.black.cgColor
        imageLayer.frame = bounds
        rootLayer.addSublayer(imageLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        imageLayer.contentsScale = window?.backingScaleFactor ?? 2.0
    }
}

// MARK: - Image Processing (nonisolated)

nonisolated enum ImageProcessor {
    static let colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func process(_ input: CIImage, settings: ProcessingSettings, forCapture: Bool) -> CIImage {
        var image = rotateAndFlip(
            input,
            rotationDegrees: settings.rotationDegrees,
            mirrorHorizontal: forCapture ? (settings.mirrorCapturedOutput && settings.isMirrored) : settings.isMirrored,
            flipVertical: settings.flipVertical
        )

        image = cropToAspect(image, aspectRatio: settings.aspectRatio)

        let baseExtent = CGRect(origin: .zero, size: image.extent.size)
        if settings.zoomFactor > 1.001 {
            let zoom = CGFloat(settings.zoomFactor)
            let newW = baseExtent.width / zoom
            let newH = baseExtent.height / zoom
            let cropRect = CGRect(
                x: baseExtent.midX - newW / 2,
                y: baseExtent.midY - newH / 2,
                width: newW,
                height: newH
            )
            image = image.cropped(to: cropRect)
            let transform = CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y)
                .concatenating(CGAffineTransform(scaleX: zoom, y: zoom))
            image = image.transformed(by: transform).cropped(to: baseExtent)
        }

        image = applyColorAndFilter(
            image,
            exposure: settings.exposure,
            contrast: settings.contrast,
            saturation: settings.saturation,
            warmth: settings.warmth,
            filter: settings.filter
        )
        return image.cropped(to: baseExtent)
    }

    static func processPhotoEdit(_ input: CIImage, settings: PhotoEditSettings) -> CIImage {
        var image = rotateAndFlip(
            input,
            rotationDegrees: settings.rotationDegrees,
            mirrorHorizontal: settings.mirrorHorizontal,
            flipVertical: settings.flipVertical
        )

        image = cropToAspect(image, aspectRatio: settings.aspectRatio)
        let baseExtent = CGRect(origin: .zero, size: image.extent.size)

        image = applyColorAndFilter(
            image,
            exposure: settings.exposure,
            contrast: settings.contrast,
            saturation: settings.saturation,
            warmth: settings.warmth,
            filter: settings.filter
        )

        if settings.vignette > 0.01 {
            let f = CIFilter.vignette()
            f.inputImage = image.cropped(to: baseExtent)
            f.intensity = Float(settings.vignette * 1.8)
            f.radius = Float(1.6)
            image = f.outputImage ?? image
        }

        if settings.sharpness > 0.01 {
            let f = CIFilter.sharpenLuminance()
            f.inputImage = image.cropped(to: baseExtent)
            f.sharpness = Float(settings.sharpness * 1.4)
            image = f.outputImage ?? image
        }

        return image.cropped(to: baseExtent)
    }

    static func processVideoFrame(_ input: CIImage, settings: VideoEditSettings, targetSize: CGSize) -> CIImage {
        var image = rotateAndFlip(
            input,
            rotationDegrees: settings.rotationDegrees,
            mirrorHorizontal: settings.mirrorHorizontal,
            flipVertical: settings.flipVertical
        )

        let targetRect = CGRect(origin: .zero, size: targetSize)
        if image.extent.width > 0 && image.extent.height > 0 {
            let sx = targetSize.width / image.extent.width
            let sy = targetSize.height / image.extent.height
            image = image.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        }

        image = applyColorAndFilter(
            image,
            exposure: settings.exposure,
            contrast: settings.contrast,
            saturation: settings.saturation,
            warmth: settings.warmth,
            filter: settings.filter
        )
        return image.cropped(to: targetRect)
    }

    private static func rotateAndFlip(_ input: CIImage, rotationDegrees: Int, mirrorHorizontal: Bool, flipVertical: Bool) -> CIImage {
        var image = input
        let normalized = ((rotationDegrees % 360) + 360) % 360
        switch normalized {
        case 90: image = image.oriented(.right)
        case 180: image = image.oriented(.down)
        case 270: image = image.oriented(.left)
        default: break
        }

        if image.extent.origin != .zero {
            image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        }

        let sx: CGFloat = mirrorHorizontal ? -1 : 1
        let sy: CGFloat = flipVertical ? -1 : 1
        if sx != 1 || sy != 1 {
            let ext = image.extent
            let transform = CGAffineTransform(translationX: -ext.midX, y: -ext.midY)
                .concatenating(CGAffineTransform(scaleX: sx, y: sy))
                .concatenating(CGAffineTransform(translationX: ext.midX, y: ext.midY))
            image = image.transformed(by: transform)
            image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        }
        return image
    }

    private static func cropToAspect(_ input: CIImage, aspectRatio: AspectRatioOption) -> CIImage {
        guard let targetRatio = aspectRatio.value else { return input }
        let ext = input.extent
        let currentRatio = ext.width / max(ext.height, 1)
        let cropRect: CGRect
        if currentRatio > targetRatio {
            let w = ext.height * targetRatio
            cropRect = CGRect(x: ext.midX - w / 2, y: ext.minY, width: w, height: ext.height)
        } else {
            let h = ext.width / targetRatio
            cropRect = CGRect(x: ext.minX, y: ext.midY - h / 2, width: ext.width, height: h)
        }
        return input
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))
    }

    static func applyColorAndFilter(_ input: CIImage, exposure: Double, contrast: Double, saturation: Double, warmth: Double, filter: CameraFilter) -> CIImage {
        var image = input

        if abs(exposure) > 0.01 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = image
            f.ev = Float(exposure)
            image = f.outputImage ?? image
        }

        if abs(contrast - 1.0) > 0.01 || abs(saturation - 1.0) > 0.01 {
            let f = CIFilter.colorControls()
            f.inputImage = image
            f.contrast = Float(contrast)
            f.saturation = Float(saturation)
            image = f.outputImage ?? image
        }

        if abs(warmth) > 0.01 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = image
            f.neutral = CIVector(x: CGFloat(6500 + warmth * 2000), y: 0)
            f.targetNeutral = CIVector(x: 6500, y: 0)
            image = f.outputImage ?? image
        }

        return applyPreset(filter, to: image)
    }

    static func applyPreset(_ filter: CameraFilter, to image: CIImage) -> CIImage {
        switch filter {
        case .none:
            return image
        case .mono:
            let f = CIFilter.photoEffectMono()
            f.inputImage = image
            return f.outputImage ?? image
        case .noir:
            let f = CIFilter.photoEffectNoir()
            f.inputImage = image
            return f.outputImage ?? image
        case .chrome:
            let f = CIFilter.photoEffectChrome()
            f.inputImage = image
            return f.outputImage ?? image
        case .fade:
            let f = CIFilter.photoEffectFade()
            f.inputImage = image
            return f.outputImage ?? image
        case .instant:
            let f = CIFilter.photoEffectInstant()
            f.inputImage = image
            return f.outputImage ?? image
        case .process:
            let f = CIFilter.photoEffectProcess()
            f.inputImage = image
            return f.outputImage ?? image
        case .transfer:
            let f = CIFilter.photoEffectTransfer()
            f.inputImage = image
            return f.outputImage ?? image
        case .sepia:
            let f = CIFilter.sepiaTone()
            f.inputImage = image
            f.intensity = 0.85
            return f.outputImage ?? image
        }
    }

    static func encode(_ image: CIImage, context: CIContext, format: PhotoFormat, jpegQuality: Double) -> Data? {
        switch format {
        case .jpeg:
            let options: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: jpegQuality
            ]
            return context.jpegRepresentation(of: image, colorSpace: colorSpace, options: options)
        case .heic:
            let options: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: jpegQuality
            ]
            return context.heifRepresentation(of: image, format: .RGBA8, colorSpace: colorSpace, options: options)
        case .png:
            return context.pngRepresentation(of: image, format: .RGBA8, colorSpace: colorSpace, options: [:])
        }
    }
}

// MARK: - Media Editor Engine (nonisolated)

nonisolated enum MediaEditor {
    static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func renderPhotoPreview(from source: CIImage, settings: PhotoEditSettings, maxDimension: CGFloat = 1280) -> CGImage? {
        let ext = source.extent
        let scale = min(1.0, maxDimension / max(max(ext.width, ext.height), 1))
        let working = scale < 0.999
            ? source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : source
        let processed = ImageProcessor.processPhotoEdit(working, settings: settings)
        return ciContext.createCGImage(processed, from: processed.extent, format: .BGRA8, colorSpace: ImageProcessor.colorSpace)
    }

    static func saveEditedPhoto(sourceURL: URL, outputURL: URL, settings: PhotoEditSettings, format: PhotoFormat, quality: Double) throws {
        guard let source = CIImage(contentsOf: sourceURL, options: [.applyOrientationProperty: true]) else {
            throw NSError(domain: "MACamera", code: -20, userInfo: [NSLocalizedDescriptionKey: "Kaynak fotoğraf okunamadı."])
        }
        let processed = ImageProcessor.processPhotoEdit(source, settings: settings)
        guard let data = ImageProcessor.encode(processed, context: ciContext, format: format, jpegQuality: quality) else {
            throw NSError(domain: "MACamera", code: -21, userInfo: [NSLocalizedDescriptionKey: "Fotoğraf işlenemedi."])
        }
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: outputURL, options: .atomic)
    }

    static func exportVideo(sourceURL: URL, outputURL: URL, settings: VideoEditSettings) async throws {
        let asset = AVURLAsset(url: sourceURL)
        let fullDuration = try await asset.load(.duration)
        let totalSeconds = max(0.2, CMTimeGetSeconds(fullDuration))

        let startSec = max(0, min(settings.trimStart, totalSeconds - 0.15))
        let endSec = max(startSec + 0.15, min(settings.trimEnd > 0 ? settings.trimEnd : totalSeconds, totalSeconds))
        let trimRange = CMTimeRange(
            start: CMTime(seconds: startSec, preferredTimescale: 600),
            duration: CMTime(seconds: endSec - startSec, preferredTimescale: 600)
        )

        let composition = AVMutableComposition()
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let srcVideo = videoTracks.first,
              let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "MACamera", code: -30, userInfo: [NSLocalizedDescriptionKey: "Video izi bulunamadı."])
        }

        try compVideo.insertTimeRange(trimRange, of: srcVideo, at: .zero)
        let preferredTransform = try await srcVideo.load(.preferredTransform)
        compVideo.preferredTransform = preferredTransform

        if !settings.muteAudio {
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let srcAudio = audioTracks.first,
               let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try? compAudio.insertTimeRange(trimRange, of: srcAudio, at: .zero)
            }
        }

        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw NSError(domain: "MACamera", code: -31, userInfo: [NSLocalizedDescriptionKey: "Video dışa aktarıcı başlatılamadı."])
        }

        if settings.needsVisualProcessing {
            let naturalSize = try await srcVideo.load(.naturalSize)
            let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
            let orientedW = max(2, Int(abs(transformedRect.width).rounded()) & ~1)
            let orientedH = max(2, Int(abs(transformedRect.height).rounded()) & ~1)
            let rotated = (settings.rotationDegrees % 180 != 0)
            let targetSize = rotated
                ? CGSize(width: orientedH, height: orientedW)
                : CGSize(width: orientedW, height: orientedH)

            let editSettings = settings
            let videoComp = AVMutableVideoComposition(asset: composition) { request in
                let processed = ImageProcessor.processVideoFrame(request.sourceImage, settings: editSettings, targetSize: targetSize)
                request.finish(with: processed, context: nil)
            }
            videoComp.renderSize = targetSize
            videoComp.frameDuration = CMTime(value: 1, timescale: 30)
            exporter.videoComposition = videoComp
        }

        if #available(macOS 15.0, *) {
            try await exporter.export(to: outputURL, as: .mov)
        } else {
            exporter.outputURL = outputURL
            exporter.outputFileType = .mov
            let exporterBox = SendableBox(value: exporter)
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                exporterBox.value.exportAsynchronously {
                    switch exporterBox.value.status {
                    case .completed:
                        continuation.resume()
                    default:
                        let err = exporterBox.value.error ?? NSError(domain: "MACamera", code: -32, userInfo: [NSLocalizedDescriptionKey: "Video kaydedilemedi."])
                        continuation.resume(throwing: err)
                    }
                }
            }
        }
    }
}

// MARK: - Capture Engine (nonisolated)

nonisolated final class CaptureEngine: NSObject, @unchecked Sendable,
                                      AVCaptureVideoDataOutputSampleBufferDelegate,
                                      AVCaptureAudioDataOutputSampleBufferDelegate,
                                      AVCapturePhotoCaptureDelegate {
    private enum RecordingState {
        case idle
        case recording
        case paused
        case finishing
    }

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "macamera.session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "macamera.video", qos: .userInteractive)
    private let audioQueue = DispatchQueue(label: "macamera.audio", qos: .userInitiated)
    private let writerQueue = DispatchQueue(label: "macamera.writer", qos: .userInitiated)

    // Lazy CIContext: açılışta ana thread'de shader derlemez
    private var _ciContext: CIContext?
    private func getCIContext() -> CIContext {
        stateLock.lock()
        defer { stateLock.unlock() }
        if let existing = _ciContext { return existing }
        let created = CIContext(options: [
            .useSoftwareRenderer: false,
            .cacheIntermediates: false
        ])
        _ciContext = created
        return created
    }

    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let photoOutput = AVCapturePhotoOutput()

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var isConfigured = false
    private var shouldBeRunning = false
    private var lastCameraID: String?
    private var lastMicID: String?
    private var lastQuality: VideoQuality = .hd1080
    private var lastFPS = 30
    private var lastIncludeAudioInput = false
    private var runtimeRetryCount = 0
    private var lastRuntimeRetryTime: CFTimeInterval = 0
    private var defaultObserverTokens: [NSObjectProtocol] = []
    private var workspaceObserverTokens: [NSObjectProtocol] = []

    private let stateLock = NSLock()
    private var settings = ProcessingSettings()
    private var latestRawFrame: CIImage?
    private var pendingPreviewFrame: CGImage?
    private var previewDrainScheduled = false
    private var lastThumbnailTime: CFTimeInterval = 0
    private var shouldPublishFilterThumbs = false
    private var targetFPS = 30
    private var isRecordingFlag = false
    private var pendingPhotoContexts: [Int64: (format: PhotoFormat, quality: Double, url: URL)] = [:]

    private var assetWriter: AVAssetWriter?
    private var writerVideoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var writerAudioInput: AVAssetWriterInput?
    private var recordingState: RecordingState = .idle
    private var writerSessionStarted = false
    private var writerOutputURL: URL?
    private var writerDimensions: CGSize = .zero
    private var writerIncludeAudio = true
    private var cachedAudioFormat: CMAudioFormatDescription?
    private var recordingStartPTS: CMTime = .invalid
    private var lastRawVideoPTS: CMTime = .invalid
    private var lastAdjustedVideoPTS: CMTime = .invalid
    private var lastAudioPTS: CMTime = .invalid
    private var pausedAtRawPTS: CMTime = .invalid
    private var totalTimeOffset: CMTime = .zero
    private var needsOffsetRecalc = false
    private var lastDurationReport: CFTimeInterval = 0
    private var frameStepDuration = CMTime(value: 1, timescale: 30)
    private var videoFramesAppended = 0

    var onPreviewFrame: (@Sendable (CGImage) -> Void)?
    var onFilterThumbnails: (@Sendable ([CameraFilter: CGImage]) -> Void)?
    var onRecordingDuration: (@Sendable (TimeInterval) -> Void)?
    var onRecordingFinished: (@Sendable (Result<URL, Error>) -> Void)?
    var onPhotoFinished: (@Sendable (Result<URL, Error>) -> Void)?
    var onSessionError: (@Sendable (String) -> Void)?
    var onWarning: (@Sendable (String) -> Void)?

    override init() {
        super.init()
        startSessionObservers()
    }

    deinit {
        for token in defaultObserverTokens {
            NotificationCenter.default.removeObserver(token)
        }
        for token in workspaceObserverTokens {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    private func startSessionObservers() {
        let errorToken = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: session,
            queue: nil
        ) { [weak self] notification in
            let nsError = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError
            let message = nsError?.localizedDescription ?? "Bilinmeyen kamera oturumu hatası."
            self?.handleRuntimeError(message: message)
        }
        defaultObserverTokens.append(errorToken)

        let wakeToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.sessionQueue.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.shouldBeRunning else { return }
                if !self.session.isRunning || self.videoInput == nil {
                    self.performRestart(
                        cameraID: self.lastCameraID,
                        micID: self.lastMicID,
                        quality: self.lastQuality,
                        fps: self.lastFPS,
                        includeAudioInput: self.lastIncludeAudioInput,
                        fallbackToSafeFormat: false
                    )
                }
            }
        }
        workspaceObserverTokens.append(wakeToken)
    }

    private func handleRuntimeError(message: String) {
        sessionQueue.async { [weak self] in
            guard let self, self.shouldBeRunning else { return }
            let now = CACurrentMediaTime()
            if (now - self.lastRuntimeRetryTime) > 10.0 {
                self.runtimeRetryCount = 0
            }
            self.lastRuntimeRetryTime = now
            if self.runtimeRetryCount < 2 {
                self.runtimeRetryCount += 1
                self.performRestart(
                    cameraID: self.lastCameraID,
                    micID: self.lastMicID,
                    quality: self.lastQuality,
                    fps: self.lastFPS,
                    includeAudioInput: self.lastIncludeAudioInput,
                    fallbackToSafeFormat: self.runtimeRetryCount >= 2
                )
            } else {
                self.stopRecordingIfNeeded()
                self.onSessionError?("Kamera oturumu hatası: \(message)")
            }
        }
    }

    func updateSettings(_ newSettings: ProcessingSettings) {
        stateLock.lock()
        settings = newSettings
        stateLock.unlock()
    }

    func setFilterThumbnailsEnabled(_ enabled: Bool) {
        stateLock.lock()
        shouldPublishFilterThumbs = enabled
        lastThumbnailTime = 0
        stateLock.unlock()
    }

    func start(cameraID: String?, micID: String?, quality: VideoQuality, fps: Int, includeAudioInput: Bool) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.shouldBeRunning = true
            self.lastCameraID = cameraID
            self.lastMicID = micID
            self.lastQuality = quality
            self.lastFPS = fps
            self.lastIncludeAudioInput = includeAudioInput
            self.setTargetFPS(fps)

            if !self.isConfigured || self.videoInput == nil {
                guard self.configureSession(
                    cameraID: cameraID,
                    micID: micID,
                    quality: quality,
                    fps: fps,
                    includeAudioInput: includeAudioInput,
                    fallbackToSafeFormat: false
                ) else {
                    return
                }
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            self.ensureVideoConnectionEnabled()
        }
    }

    func startIfNeeded(cameraID: String?, micID: String?, quality: VideoQuality, fps: Int, includeAudioInput: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, self.shouldBeRunning else { return }
            if !self.isConfigured || self.videoInput == nil || !self.session.isRunning {
                self.performRestart(
                    cameraID: cameraID ?? self.lastCameraID,
                    micID: micID ?? self.lastMicID,
                    quality: quality,
                    fps: fps,
                    includeAudioInput: includeAudioInput,
                    fallbackToSafeFormat: false
                )
            }
        }
    }

    func restart(cameraID: String?, micID: String?, quality: VideoQuality, fps: Int, includeAudioInput: Bool, fallbackToSafeFormat: Bool = false) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.shouldBeRunning = true
            self.performRestart(
                cameraID: cameraID,
                micID: micID,
                quality: quality,
                fps: fps,
                includeAudioInput: includeAudioInput,
                fallbackToSafeFormat: fallbackToSafeFormat
            )
        }
    }

    private func performRestart(cameraID: String?, micID: String?, quality: VideoQuality, fps: Int, includeAudioInput: Bool, fallbackToSafeFormat: Bool) {
        lastCameraID = cameraID
        lastMicID = micID
        lastQuality = quality
        lastFPS = fps
        lastIncludeAudioInput = includeAudioInput
        setTargetFPS(fallbackToSafeFormat ? 30 : fps)

        if session.isRunning {
            session.stopRunning()
        }

        session.beginConfiguration()
        for input in session.inputs {
            session.removeInput(input)
        }
        for output in session.outputs {
            session.removeOutput(output)
        }
        videoInput = nil
        audioInput = nil
        isConfigured = false
        session.commitConfiguration()

        writerQueue.async { [weak self] in
            self?.cachedAudioFormat = nil
        }

        guard configureSession(
            cameraID: cameraID,
            micID: micID,
            quality: quality,
            fps: fps,
            includeAudioInput: includeAudioInput,
            fallbackToSafeFormat: fallbackToSafeFormat
        ) else {
            return
        }

        if !session.isRunning {
            session.startRunning()
        }
        ensureVideoConnectionEnabled()
    }

    func stop() {
        stopRecordingIfNeeded()
        stateLock.lock()
        pendingPreviewFrame = nil
        latestRawFrame = nil
        stateLock.unlock()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.shouldBeRunning = false
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func ensureAudioInput(micID: String?) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.lastMicID = micID
            self.lastIncludeAudioInput = true
            guard self.isConfigured, self.audioInput == nil else { return }
            guard let mic = self.resolveAudioDevice(preferredID: micID) else { return }
            guard let input = try? AVCaptureDeviceInput(device: mic) else { return }

            self.session.beginConfiguration()
            self.ensureAudioOutputAdded()
            if self.session.canAddInput(input) {
                self.session.addInput(input)
                self.audioInput = input
            }
            self.session.commitConfiguration()
        }
    }

    func switchCamera(to id: String, fps: Int) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.lastCameraID = id
            self.lastFPS = fps
            self.setTargetFPS(fps)

            if !self.isConfigured || self.videoInput == nil {
                self.performRestart(
                    cameraID: id,
                    micID: self.lastMicID,
                    quality: self.lastQuality,
                    fps: fps,
                    includeAudioInput: self.lastIncludeAudioInput,
                    fallbackToSafeFormat: false
                )
                return
            }

            if self.videoInput?.device.uniqueID == id {
                if !self.session.isRunning && self.shouldBeRunning {
                    self.session.startRunning()
                }
                self.ensureVideoConnectionEnabled()
                return
            }

            guard let device = AVCaptureDevice(uniqueID: id) else {
                self.onWarning?("Seçilen kamera bulunamadı.")
                return
            }

            let newInput: AVCaptureDeviceInput
            do {
                newInput = try AVCaptureDeviceInput(device: device)
            } catch {
                self.onWarning?("Kamera açılamadı: \(error.localizedDescription)")
                return
            }

            let previousInput = self.videoInput
            self.session.beginConfiguration()
            if let previousInput {
                self.session.removeInput(previousInput)
            }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
                self.applyBestPreset(for: self.lastQuality)
            } else {
                if let previousInput, self.session.canAddInput(previousInput) {
                    self.session.addInput(previousInput)
                }
                self.session.commitConfiguration()
                self.onWarning?("Seçilen kamera bu oturuma eklenemedi.")
                return
            }
            self.session.commitConfiguration()

            self.ensureVideoConnectionEnabled()
            self.applyFPS(fps, to: device)
            if self.shouldBeRunning && !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func switchMicrophone(to id: String?) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.lastMicID = id
            self.lastIncludeAudioInput = (id != nil)
            guard self.isConfigured else { return }

            if id == nil {
                guard let current = self.audioInput else { return }
                self.session.beginConfiguration()
                self.session.removeInput(current)
                self.audioInput = nil
                self.session.commitConfiguration()
                self.writerQueue.async { [weak self] in
                    self?.cachedAudioFormat = nil
                }
                return
            }

            if self.audioInput?.device.uniqueID == id { return }
            guard let device = id.flatMap({ AVCaptureDevice(uniqueID: $0) }),
                  let newInput = try? AVCaptureDeviceInput(device: device) else {
                self.onWarning?("Seçilen mikrofon açılamadı.")
                return
            }

            let previousInput = self.audioInput
            self.session.beginConfiguration()
            self.ensureAudioOutputAdded()
            if let previousInput {
                self.session.removeInput(previousInput)
            }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.audioInput = newInput
            } else if let previousInput, self.session.canAddInput(previousInput) {
                self.session.addInput(previousInput)
            }
            self.session.commitConfiguration()
            self.writerQueue.async { [weak self] in
                self?.cachedAudioFormat = nil
            }
        }
    }

    func updateVideoQuality(_ quality: VideoQuality, fps: Int) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.lastQuality = quality
            self.lastFPS = fps
            self.setTargetFPS(fps)
            guard self.isConfigured, self.videoInput != nil else { return }

            self.session.beginConfiguration()
            self.applyBestPreset(for: quality)
            self.session.commitConfiguration()
            self.ensureVideoConnectionEnabled()

            if let device = self.videoInput?.device {
                self.applyFPS(fps, to: device)
            }
        }
    }

    func capturePhoto(to url: URL, format: PhotoFormat, quality: Double, forceVideoFrame: Bool) {
        stateLock.lock()
        let currentSettings = settings
        let fallbackBox = latestRawFrame.map { SendableBox(value: $0) }
        stateLock.unlock()

        if !forceVideoFrame {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if let connection = self.photoOutput.connection(with: .video), connection.isEnabled, connection.isActive {
                    let photoSettings = AVCapturePhotoSettings()
                    self.stateLock.lock()
                    self.pendingPhotoContexts[photoSettings.uniqueID] = (format, quality, url)
                    self.stateLock.unlock()
                    self.photoOutput.capturePhoto(with: photoSettings, delegate: self)
                } else if let frame = fallbackBox?.value {
                    self.saveCIImageAsPhoto(frame, settings: currentSettings, format: format, quality: quality, url: url)
                } else {
                    self.onPhotoFinished?(.failure(NSError(domain: "MACamera", code: -1, userInfo: [NSLocalizedDescriptionKey: "Kamera karesi hazır değil."])))
                }
            }
        } else {
            videoQueue.async { [weak self] in
                guard let self else { return }
                self.stateLock.lock()
                let frame = self.latestRawFrame
                let activeSettings = self.settings
                self.stateLock.unlock()
                guard let frame else {
                    self.onPhotoFinished?(.failure(NSError(domain: "MACamera", code: -1, userInfo: [NSLocalizedDescriptionKey: "Kamera karesi hazır değil."])))
                    return
                }
                self.saveCIImageAsPhoto(frame, settings: activeSettings, format: format, quality: quality, url: url)
            }
        }
    }

    func startRecording(to url: URL, includeAudio: Bool) {
        writerQueue.async { [weak self] in
            guard let self, self.recordingState == .idle else { return }
            self.writerOutputURL = url
            self.writerIncludeAudio = includeAudio
            self.writerSessionStarted = false
            self.recordingStartPTS = .invalid
            self.lastRawVideoPTS = .invalid
            self.lastAdjustedVideoPTS = .invalid
            self.lastAudioPTS = .invalid
            self.pausedAtRawPTS = .invalid
            self.totalTimeOffset = .zero
            self.needsOffsetRecalc = false
            self.lastDurationReport = 0
            self.videoFramesAppended = 0
            self.recordingState = .recording
            self.setRecordingFlag(true)
        }
    }

    func pauseRecording() {
        writerQueue.async { [weak self] in
            guard let self, self.recordingState == .recording else { return }
            self.recordingState = .paused
            self.setRecordingFlag(false)
            self.pausedAtRawPTS = self.lastRawVideoPTS
            self.needsOffsetRecalc = true
        }
    }

    func resumeRecording() {
        writerQueue.async { [weak self] in
            guard let self, self.recordingState == .paused else { return }
            self.recordingState = .recording
            self.setRecordingFlag(true)
        }
    }

    func stopRecordingIfNeeded() {
        writerQueue.async { [weak self] in
            guard let self else { return }
            guard self.recordingState == .recording || self.recordingState == .paused else { return }
            self.recordingState = .finishing
            self.setRecordingFlag(false)

            guard let writer = self.assetWriter,
                  self.writerSessionStarted,
                  let outputURL = self.writerOutputURL else {
                let urlToClean = self.writerOutputURL
                self.resetWriterState()
                if let urlToClean { try? FileManager.default.removeItem(at: urlToClean) }
                self.onRecordingFinished?(.failure(NSError(domain: "MACamera", code: -2, userInfo: [NSLocalizedDescriptionKey: "Kayıt başlatılamadan durduruldu."])))
                return
            }

            guard writer.status == .writing, self.videoFramesAppended > 0 else {
                let errMessage = self.videoFramesAppended == 0
                    ? "Yeterli video karesi kaydedilemedi."
                    : Self.describeError(writer.error)
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outputURL)
                self.resetWriterState()
                self.onRecordingFinished?(.failure(NSError(domain: "MACamera", code: -3, userInfo: [NSLocalizedDescriptionKey: errMessage])))
                return
            }

            self.writerVideoInput?.markAsFinished()
            self.writerAudioInput?.markAsFinished()

            let writerBox = SendableBox(value: writer)
            writer.finishWriting { [weak self] in
                guard let self else { return }
                let status = writerBox.value.status
                let error = writerBox.value.error
                self.writerQueue.async {
                    self.resetWriterState()
                    if status == .completed {
                        self.onRecordingFinished?(.success(outputURL))
                    } else {
                        try? FileManager.default.removeItem(at: outputURL)
                        let msg = Self.describeError(error)
                        self.onRecordingFinished?(.failure(NSError(domain: "MACamera", code: -4, userInfo: [NSLocalizedDescriptionKey: msg])))
                    }
                }
            }
        }
    }

    private func setTargetFPS(_ fps: Int) {
        stateLock.lock()
        targetFPS = fps
        stateLock.unlock()
        frameStepDuration = CMTime(value: 1, timescale: CMTimeScale(max(15, fps)))
    }

    private func setRecordingFlag(_ value: Bool) {
        stateLock.lock()
        isRecordingFlag = value
        stateLock.unlock()
    }

    private static func describeError(_ error: Error?) -> String {
        guard let error else { return "Video dosyası yazılamadı." }
        let ns = error as NSError
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            return "\(ns.localizedDescription) (kod \(ns.code) / alt \(underlying.code): \(underlying.localizedDescription))"
        }
        return "\(ns.localizedDescription) (kod \(ns.code))"
    }

    // MARK: Device Discovery

    static func discoverVideoDevices() -> [AVCaptureDevice] {
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            types = [.builtInWideAngleCamera, .continuityCamera, .external]
        } else {
            types = [.builtInWideAngleCamera, .externalUnknown]
        }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
    }

    static func discoverAudioDevices() -> [AVCaptureDevice] {
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            types = [.microphone]
        } else {
            types = [.builtInMicrophone, .externalUnknown]
        }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified).devices
    }

    static func videoDeviceInfos() -> [MediaDeviceInfo] {
        discoverVideoDevices().map { MediaDeviceInfo(id: $0.uniqueID, name: $0.localizedName) }
    }

    static func audioDeviceInfos() -> [MediaDeviceInfo] {
        discoverAudioDevices().map { MediaDeviceInfo(id: $0.uniqueID, name: $0.localizedName) }
    }

    private func resolveVideoDevice(preferredID: String?) -> AVCaptureDevice? {
        if let id = preferredID, let device = AVCaptureDevice(uniqueID: id), device.isConnected, !device.isSuspended {
            return device
        }
        if let def = AVCaptureDevice.default(for: .video), def.isConnected, !def.isSuspended {
            return def
        }
        let discovered = Self.discoverVideoDevices()
        return discovered.first(where: { $0.isConnected && !$0.isSuspended }) ?? discovered.first
    }

    private func resolveAudioDevice(preferredID: String?) -> AVCaptureDevice? {
        if let id = preferredID, let device = AVCaptureDevice(uniqueID: id), device.isConnected, !device.isSuspended {
            return device
        }
        if let def = AVCaptureDevice.default(for: .audio), def.isConnected, !def.isSuspended {
            return def
        }
        let discovered = Self.discoverAudioDevices()
        return discovered.first(where: { $0.isConnected && !$0.isSuspended }) ?? discovered.first
    }

    // MARK: Private Session Setup

    @discardableResult
    private func configureSession(
        cameraID: String?,
        micID: String?,
        quality: VideoQuality,
        fps: Int,
        includeAudioInput: Bool,
        fallbackToSafeFormat: Bool
    ) -> Bool {
        guard let camera = resolveVideoDevice(preferredID: cameraID) else {
            isConfigured = false
            onSessionError?("Kullanılabilir kamera bulunamadı. Bir kamera bağlayıp tekrar dene.")
            return false
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: camera)
        } catch {
            isConfigured = false
            onSessionError?("Kamera başlatılamadı: \(error.localizedDescription)")
            return false
        }

        session.beginConfiguration()

        guard session.canAddInput(input) else {
            session.commitConfiguration()
            isConfigured = false
            onSessionError?("Kamera girişi oturuma eklenemedi.")
            return false
        }
        session.addInput(input)
        videoInput = input

        applyBestPreset(for: fallbackToSafeFormat ? .hd720 : quality)

        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if !session.outputs.contains(videoOutput) {
            guard session.canAddOutput(videoOutput) else {
                session.commitConfiguration()
                isConfigured = false
                onSessionError?("Video çıkışı oturuma eklenemedi.")
                return false
            }
            session.addOutput(videoOutput)
        }

        if includeAudioInput {
            ensureAudioOutputAdded()
            if let mic = resolveAudioDevice(preferredID: micID),
               let micInput = try? AVCaptureDeviceInput(device: mic),
               session.canAddInput(micInput) {
                session.addInput(micInput)
                audioInput = micInput
            }
        }

        if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }

        session.commitConfiguration()
        ensureVideoConnectionEnabled()

        if !fallbackToSafeFormat {
            applyFPS(fps, to: camera)
        }

        isConfigured = true
        return true
    }

    private func ensureAudioOutputAdded() {
        audioOutput.setSampleBufferDelegate(self, queue: audioQueue)
        if !session.outputs.contains(audioOutput), session.canAddOutput(audioOutput) {
            session.addOutput(audioOutput)
        }
    }

    private func ensureVideoConnectionEnabled() {
        if let connection = videoOutput.connection(with: .video), !connection.isEnabled {
            connection.isEnabled = true
        }
    }

    private func applyBestPreset(for quality: VideoQuality) {
        let candidates: [AVCaptureSession.Preset] = [quality.preset, .high, .hd1280x720, .medium]
        for preset in candidates {
            if session.canSetSessionPreset(preset) {
                session.sessionPreset = preset
                return
            }
        }
    }

    private func applyFPS(_ fps: Int, to device: AVCaptureDevice) {
        let target = Double(fps)
        guard device.activeFormat.videoSupportedFrameRateRanges.contains(where: {
            $0.minFrameRate <= target && target <= $0.maxFrameRate
        }) else {
            return
        }
        let duration = CMTime(value: 1, timescale: CMTimeScale(fps))
        if device.activeVideoMinFrameDuration == duration && device.activeVideoMaxFrameDuration == duration {
            return
        }
        do {
            try device.lockForConfiguration()
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
        } catch {
            // Cihaz bu FPS değerini kabul etmezse varsayılanla devam et
        }
    }

    private func emitPreviewFrame(_ cgImage: CGImage) {
        guard let callback = onPreviewFrame else { return }
        stateLock.lock()
        pendingPreviewFrame = cgImage
        let shouldSchedule = !previewDrainScheduled
        if shouldSchedule {
            previewDrainScheduled = true
        }
        stateLock.unlock()

        if shouldSchedule {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.stateLock.lock()
                let latest = self.pendingPreviewFrame
                self.pendingPreviewFrame = nil
                self.previewDrainScheduled = false
                self.stateLock.unlock()
                if let latest {
                    callback(latest)
                }
            }
        }
    }

    // MARK: Sample Buffer Delegates

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput {
            handleVideoSample(sampleBuffer)
        } else if output === audioOutput {
            handleAudioSample(sampleBuffer)
        }
    }

    private func handleVideoSample(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let rawImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard rawImage.extent.width >= 1, rawImage.extent.height >= 1, !rawImage.extent.isInfinite else { return }

        stateLock.lock()
        latestRawFrame = rawImage
        let currentSettings = settings
        let publishThumbs = shouldPublishFilterThumbs
        let lastThumb = lastThumbnailTime
        let shouldRecordFrame = isRecordingFlag
        stateLock.unlock()

        let ctx = getCIContext()
        let previewCI = ImageProcessor.process(rawImage, settings: currentSettings, forCapture: false)
        if let cgImage = ctx.createCGImage(previewCI, from: previewCI.extent, format: .BGRA8, colorSpace: ImageProcessor.colorSpace) {
            emitPreviewFrame(cgImage)
        }

        let now = CACurrentMediaTime()
        if publishThumbs && (now - lastThumb) > 0.45 {
            stateLock.lock()
            lastThumbnailTime = now
            stateLock.unlock()
            generateFilterThumbnails(from: rawImage, settings: currentSettings, context: ctx)
        }

        if shouldRecordFrame {
            let captureCI = currentSettings.mirrorCapturedOutput == currentSettings.isMirrored
                ? previewCI
                : ImageProcessor.process(rawImage, settings: currentSettings, forCapture: true)
            let frameBox = SendableBox(value: captureCI)
            writerQueue.sync { [weak self] in
                self?.appendVideoFrame(frameBox.value, rawPTS: pts, context: ctx)
            }
        }
    }

    private func handleAudioSample(_ sampleBuffer: CMSampleBuffer) {
        let bufferBox = SendableBox(value: sampleBuffer)
        writerQueue.async { [weak self] in
            guard let self else { return }
            let sb = bufferBox.value
            if let formatDesc = CMSampleBufferGetFormatDescription(sb) {
                self.cachedAudioFormat = formatDesc
            }
            guard self.recordingState == .recording,
                  self.writerSessionStarted,
                  !self.needsOffsetRecalc,
                  self.writerIncludeAudio,
                  let writer = self.assetWriter,
                  writer.status == .writing,
                  let audioInput = self.writerAudioInput,
                  audioInput.isReadyForMoreMediaData else {
                return
            }

            let bufferToAppend: CMSampleBuffer?
            if self.totalTimeOffset > .zero {
                bufferToAppend = self.adjustSampleBuffer(sb, offset: self.totalTimeOffset)
            } else {
                bufferToAppend = sb
            }

            guard let finalBuffer = bufferToAppend else { return }
            let adjustedPTS = CMSampleBufferGetPresentationTimeStamp(finalBuffer)
            guard self.recordingStartPTS.isValid, adjustedPTS >= self.recordingStartPTS else { return }
            if self.lastAudioPTS.isValid && adjustedPTS <= self.lastAudioPTS { return }

            if audioInput.append(finalBuffer) {
                self.lastAudioPTS = adjustedPTS
            } else if writer.status == .failed {
                self.abortFailedWriter(writer)
            }
        }
    }

    private func generateFilterThumbnails(from rawImage: CIImage, settings: ProcessingSettings, context: CIContext) {
        var baseSettings = settings
        baseSettings.filter = .none
        let baseCI = ImageProcessor.process(rawImage, settings: baseSettings, forCapture: false)
        let targetWidth: CGFloat = 128
        let scale = targetWidth / max(baseCI.extent.width, 1)
        let scaled = baseCI.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let thumbExtent = CGRect(origin: .zero, size: scaled.extent.size)

        var thumbs: [CameraFilter: CGImage] = [:]
        for filter in CameraFilter.allCases {
            let filtered = ImageProcessor.applyPreset(filter, to: scaled).cropped(to: thumbExtent)
            if let cg = context.createCGImage(filtered, from: thumbExtent, format: .BGRA8, colorSpace: ImageProcessor.colorSpace) {
                thumbs[filter] = cg
            }
        }
        onFilterThumbnails?(thumbs)
    }

    // MARK: Photo Delegate

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        stateLock.lock()
        let ctx = pendingPhotoContexts.removeValue(forKey: photo.resolvedSettings.uniqueID)
        let currentSettings = settings
        let fallbackBox = latestRawFrame.map { SendableBox(value: $0) }
        stateLock.unlock()

        guard let ctx else { return }

        if let error {
            if let frame = fallbackBox?.value {
                saveCIImageAsPhoto(frame, settings: currentSettings, format: ctx.format, quality: ctx.quality, url: ctx.url)
            } else {
                onPhotoFinished?(.failure(error))
            }
            return
        }

        guard let rawData = photo.fileDataRepresentation(), let ciImage = CIImage(data: rawData) else {
            if let frame = fallbackBox?.value {
                saveCIImageAsPhoto(frame, settings: currentSettings, format: ctx.format, quality: ctx.quality, url: ctx.url)
            } else {
                onPhotoFinished?(.failure(NSError(domain: "MACamera", code: -4, userInfo: [NSLocalizedDescriptionKey: "Fotoğraf verisi okunamadı."])))
            }
            return
        }

        saveCIImageAsPhoto(ciImage, settings: currentSettings, format: ctx.format, quality: ctx.quality, url: ctx.url)
    }

    private func saveCIImageAsPhoto(_ rawImage: CIImage, settings: ProcessingSettings, format: PhotoFormat, quality: Double, url: URL) {
        guard rawImage.extent.width >= 1, rawImage.extent.height >= 1, !rawImage.extent.isInfinite else {
            onPhotoFinished?(.failure(NSError(domain: "MACamera", code: -5, userInfo: [NSLocalizedDescriptionKey: "Geçersiz görüntü boyutu."])))
            return
        }
        let processed = ImageProcessor.process(rawImage, settings: settings, forCapture: true)
        guard let data = ImageProcessor.encode(processed, context: getCIContext(), format: format, jpegQuality: quality) else {
            onPhotoFinished?(.failure(NSError(domain: "MACamera", code: -5, userInfo: [NSLocalizedDescriptionKey: "Fotoğraf işlenemedi."])))
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            onPhotoFinished?(.success(url))
        } catch {
            onPhotoFinished?(.failure(error))
        }
    }

    // MARK: Video Writer Helpers

    private func appendVideoFrame(_ image: CIImage, rawPTS: CMTime, context: CIContext) {
        guard recordingState == .recording else { return }

        if !writerSessionStarted {
            let setupResult = setupAssetWriter(for: image.extent.size, startPTS: rawPTS)
            if !setupResult.success {
                let urlToClean = writerOutputURL
                resetWriterState()
                if let urlToClean { try? FileManager.default.removeItem(at: urlToClean) }
                onRecordingFinished?(.failure(NSError(domain: "MACamera", code: -6, userInfo: [NSLocalizedDescriptionKey: setupResult.errorMessage ?? "Video kaydedici başlatılamadı."])))
                return
            }
        }

        guard let writer = assetWriter,
              writer.status == .writing else {
            if let writer = assetWriter {
                abortFailedWriter(writer)
            }
            return
        }

        guard let writerVideoInput,
              let pixelBufferAdaptor,
              let pool = pixelBufferAdaptor.pixelBufferPool,
              writerVideoInput.isReadyForMoreMediaData else {
            return
        }

        if needsOffsetRecalc {
            if pausedAtRawPTS.isValid {
                let rawGap = CMTimeSubtract(rawPTS, pausedAtRawPTS)
                let adjustedGap = CMTimeSubtract(rawGap, frameStepDuration)
                if adjustedGap > .zero {
                    totalTimeOffset = CMTimeAdd(totalTimeOffset, adjustedGap)
                }
            }
            needsOffsetRecalc = false
        }

        let adjustedPTS = CMTimeSubtract(rawPTS, totalTimeOffset)
        if lastAdjustedVideoPTS.isValid && adjustedPTS <= lastAdjustedVideoPTS {
            return
        }

        var bufferOut: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &bufferOut)
        guard status == kCVReturnSuccess, let pixelBuffer = bufferOut else { return }

        let targetRect = CGRect(origin: .zero, size: writerDimensions)
        let normalized = image.extent.origin == .zero
            ? image
            : image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        let sx = writerDimensions.width / max(normalized.extent.width, 1)
        let sy = writerDimensions.height / max(normalized.extent.height, 1)
        let scaledImage = normalized
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .cropped(to: targetRect)

        context.render(scaledImage, to: pixelBuffer, bounds: targetRect, colorSpace: ImageProcessor.colorSpace)

        if pixelBufferAdaptor.append(pixelBuffer, withPresentationTime: adjustedPTS) {
            videoFramesAppended += 1
            lastRawVideoPTS = rawPTS
            lastAdjustedVideoPTS = adjustedPTS

            let now = CACurrentMediaTime()
            if (now - lastDurationReport) > 0.12 {
                lastDurationReport = now
                let elapsed = max(0, CMTimeGetSeconds(CMTimeSubtract(adjustedPTS, recordingStartPTS)))
                onRecordingDuration?(elapsed)
            }
        } else if writer.status == .failed {
            abortFailedWriter(writer)
        }
    }

    private func abortFailedWriter(_ writer: AVAssetWriter) {
        let outputURL = writerOutputURL
        let message = Self.describeError(writer.error)
        writer.cancelWriting()
        resetWriterState()
        if let outputURL { try? FileManager.default.removeItem(at: outputURL) }
        onRecordingFinished?(.failure(NSError(domain: "MACamera", code: -7, userInfo: [NSLocalizedDescriptionKey: message])))
    }

    private func makeAudioOutputSettings(from formatDesc: CMAudioFormatDescription) -> [String: Any] {
        var sampleRate: Double = 48_000
        var channelCount: Int = 1
        if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)?.pointee {
            if asbd.mSampleRate > 0 { sampleRate = asbd.mSampleRate }
            if asbd.mChannelsPerFrame > 0 { channelCount = Int(asbd.mChannelsPerFrame) }
        }

        var settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channelCount
        ]

        if channelCount == 1 {
            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = kAudioChannelLayoutTag_Mono
            settings[AVChannelLayoutKey] = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
        } else if channelCount == 2 {
            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
            settings[AVChannelLayoutKey] = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
        }

        if sampleRate >= 44_100 {
            settings[AVEncoderBitRateKey] = channelCount >= 2 ? 128_000 : 64_000
        }
        return settings
    }

    private func setupAssetWriter(for size: CGSize, startPTS: CMTime) -> (success: Bool, errorMessage: String?) {
        guard let outputURL = writerOutputURL else {
            return (false, "Çıktı dosya yolu geçersiz.")
        }

        let width = max(2, Int(size.width.rounded()) & ~1)
        let height = max(2, Int(size.height.rounded()) & ~1)
        writerDimensions = CGSize(width: width, height: height)

        do {
            try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }

            let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

            stateLock.lock()
            let fps = targetFPS
            stateLock.unlock()

            let bitrate = max(2_500_000, width * height * 6)
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: bitrate,
                    AVVideoExpectedSourceFrameRateKey: fps,
                    AVVideoAllowFrameReorderingKey: false
                ]
            ]

            let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vInput.expectsMediaDataInRealTime = true

            let bufferAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vInput, sourcePixelBufferAttributes: bufferAttrs)

            guard writer.canAdd(vInput) else {
                return (false, "Video girişi kaydediciye eklenemedi.")
            }
            writer.add(vInput)

            if writerIncludeAudio, let audioFormat = cachedAudioFormat {
                let primaryAudioSettings = makeAudioOutputSettings(from: audioFormat)
                if writer.canApply(outputSettings: primaryAudioSettings, forMediaType: .audio) {
                    let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: primaryAudioSettings)
                    aInput.expectsMediaDataInRealTime = true
                    if writer.canAdd(aInput) {
                        writer.add(aInput)
                        writerAudioInput = aInput
                    }
                } else {
                    let fallbackAudioSettings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: 48_000,
                        AVNumberOfChannelsKey: 1
                    ]
                    if writer.canApply(outputSettings: fallbackAudioSettings, forMediaType: .audio) {
                        let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: fallbackAudioSettings)
                        aInput.expectsMediaDataInRealTime = true
                        if writer.canAdd(aInput) {
                            writer.add(aInput)
                            writerAudioInput = aInput
                        }
                    }
                }
            }

            guard writer.startWriting() else {
                return (false, Self.describeError(writer.error))
            }
            writer.startSession(atSourceTime: startPTS)

            assetWriter = writer
            writerVideoInput = vInput
            pixelBufferAdaptor = adaptor
            recordingStartPTS = startPTS
            writerSessionStarted = true
            return (true, nil)
        } catch {
            return (false, Self.describeError(error))
        }
    }

    private func resetWriterState() {
        assetWriter = nil
        writerVideoInput = nil
        pixelBufferAdaptor = nil
        writerAudioInput = nil
        writerOutputURL = nil
        writerSessionStarted = false
        recordingState = .idle
        setRecordingFlag(false)
        recordingStartPTS = .invalid
        lastRawVideoPTS = .invalid
        lastAdjustedVideoPTS = .invalid
        lastAudioPTS = .invalid
        pausedAtRawPTS = .invalid
        totalTimeOffset = .zero
        needsOffsetRecalc = false
        videoFramesAppended = 0
    }

    private func adjustSampleBuffer(_ sampleBuffer: CMSampleBuffer, offset: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count) == noErr,
              count > 0 else {
            return sampleBuffer
        }
        var timingInfo = [CMSampleTimingInfo](repeating: .invalid, count: count)
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: count, arrayToFill: &timingInfo, entriesNeededOut: &count) == noErr else {
            return sampleBuffer
        }
        for i in 0..<count {
            if timingInfo[i].decodeTimeStamp.isValid {
                timingInfo[i].decodeTimeStamp = CMTimeSubtract(timingInfo[i].decodeTimeStamp, offset)
            }
            if timingInfo[i].presentationTimeStamp.isValid {
                timingInfo[i].presentationTimeStamp = CMTimeSubtract(timingInfo[i].presentationTimeStamp, offset)
            }
        }
        var out: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: count,
            sampleTimingArray: &timingInfo,
            sampleBufferOut: &out
        )
        return status == noErr ? out : nil
    }
}

// MARK: - ViewModel

@MainActor
final class CameraViewModel: ObservableObject {
    let previewSurface = PreviewSurface()
    private let engine = CaptureEngine()
    private var cancellables = Set<AnyCancellable>()
    private var countdownTask: Task<Void, Never>?
    private var statusClearTask: Task<Void, Never>?
    private var frameWatchdogTask: Task<Void, Never>?
    private var autoRetryUsed = false
    private var isRequestingVideoPermission = false
    private var hasSecurityScope = false
    private var hasStarted = false

    @Published var appLanguage: AppLanguage {
        didSet {
            AppLanguage.current = appLanguage
            savePref("appLanguage", appLanguage.rawValue)
        }
    }

    @Published var cameraAuthorized = false
    @Published var permissionDenied = false
    @Published var hasFirstFrame = false
    @Published var cameraError: String?
    @Published var statusMessage: String?

    @Published var mode: CaptureMode = .photo
    @Published var isRecording = false
    @Published var isPaused = false
    @Published var recordingDuration: TimeInterval = 0
    @Published var previewSize: CGSize = CGSize(width: 1280, height: 720)
    @Published var showQuickDrawer = false
    @Published var showInspector = false
    @Published var showFilters = false {
        didSet { engine.setFilterThumbnailsEnabled(showFilters) }
    }
    @Published var showGallery = false
    @Published var showFlashOverlay = false
    @Published var fillLightEnabled = false
    @Published var fillLightIntensity: Double = 0.90
    @Published var fillLightWarmth: Double = 0.20

    @Published var filterThumbnails: [CameraFilter: CGImage] = [:]

    @Published var availableCameras: [MediaDeviceInfo] = []
    @Published var availableMics: [MediaDeviceInfo] = []
    @Published var selectedCameraID: String?
    @Published var selectedMicID: String?

    @Published var isMirrored: Bool {
        didSet { savePref("isMirrored", isMirrored); pushSettings() }
    }
    @Published var mirrorCapturedOutput: Bool {
        didSet { savePref("mirrorCapturedOutput", mirrorCapturedOutput); pushSettings() }
    }
    @Published var flipVertical: Bool {
        didSet { savePref("flipVertical", flipVertical); pushSettings() }
    }
    @Published var rotationDegrees: Int {
        didSet { savePref("rotationDegrees", rotationDegrees); pushSettings() }
    }
    @Published var selectedFilter: CameraFilter {
        didSet { savePref("selectedFilter", selectedFilter.rawValue); pushSettings() }
    }
    @Published var aspectRatio: AspectRatioOption {
        didSet { savePref("aspectRatio", aspectRatio.rawValue); pushSettings() }
    }
    @Published var gridMode: GridMode {
        didSet { savePref("gridMode", gridMode.rawValue) }
    }
    @Published var zoomFactor: Double = 1.0 {
        didSet {
            let clamped = min(max(zoomFactor, 1.0), 4.0)
            if clamped != zoomFactor { zoomFactor = clamped }
            pushSettings()
        }
    }
    @Published var exposure: Double = 0.0 { didSet { pushSettings() } }
    @Published var contrast: Double = 1.0 { didSet { pushSettings() } }
    @Published var saturation: Double = 1.0 { didSet { pushSettings() } }
    @Published var warmth: Double = 0.0 { didSet { pushSettings() } }

    @Published var timerDuration: Int {
        didSet { savePref("timerDuration", timerDuration) }
    }
    @Published var countdownRemaining: Int = 0
    @Published var photoFormat: PhotoFormat {
        didSet { savePref("photoFormat", photoFormat.rawValue) }
    }
    @Published var jpegQuality: Double {
        didSet { savePref("jpegQuality", jpegQuality) }
    }
    @Published var videoQuality: VideoQuality {
        didSet {
            savePref("videoQuality", videoQuality.rawValue)
            engine.updateVideoQuality(videoQuality, fps: targetFPS)
        }
    }
    @Published var targetFPS: Int {
        didSet {
            savePref("targetFPS", targetFPS)
            engine.updateVideoQuality(videoQuality, fps: targetFPS)
        }
    }
    @Published var recordAudio: Bool {
        didSet {
            savePref("recordAudio", recordAudio)
            if recordAudio {
                handleRecordAudioEnabled()
            }
        }
    }
    @Published var soundEnabled: Bool {
        didSet { savePref("soundEnabled", soundEnabled) }
    }
    @Published var screenFlashEnabled: Bool {
        didSet { savePref("screenFlashEnabled", screenFlashEnabled) }
    }

    @Published var saveFolderURL: URL
    @Published var recentItems: [CapturedMediaItem] = []
    @Published var latestThumbnail: NSImage?

    private let defaults = UserDefaults.standard

    init() {
        let initialLang = AppLanguage(rawValue: defaults.string(forKey: "macamera.appLanguage") ?? "") ?? .system
        appLanguage = initialLang
        AppLanguage.current = initialLang

        isMirrored = defaults.object(forKey: "macamera.isMirrored") as? Bool ?? true
        mirrorCapturedOutput = defaults.object(forKey: "macamera.mirrorCapturedOutput") as? Bool ?? true
        flipVertical = defaults.bool(forKey: "macamera.flipVertical")
        rotationDegrees = defaults.integer(forKey: "macamera.rotationDegrees")
        selectedFilter = CameraFilter(rawValue: defaults.string(forKey: "macamera.selectedFilter") ?? "") ?? .none
        aspectRatio = AspectRatioOption(rawValue: defaults.string(forKey: "macamera.aspectRatio") ?? "") ?? .original
        gridMode = GridMode(rawValue: defaults.string(forKey: "macamera.gridMode") ?? "") ?? .none
        timerDuration = defaults.integer(forKey: "macamera.timerDuration")
        photoFormat = PhotoFormat(rawValue: defaults.string(forKey: "macamera.photoFormat") ?? "") ?? .jpeg
        let storedQuality = defaults.double(forKey: "macamera.jpegQuality")
        jpegQuality = storedQuality > 0.1 ? storedQuality : 0.92
        videoQuality = VideoQuality(rawValue: defaults.string(forKey: "macamera.videoQuality") ?? "") ?? .hd1080
        let storedFPS = defaults.integer(forKey: "macamera.targetFPS")
        targetFPS = (storedFPS == 30 || storedFPS == 60) ? storedFPS : 30
        recordAudio = defaults.object(forKey: "macamera.recordAudio") as? Bool ?? true
        soundEnabled = defaults.object(forKey: "macamera.soundEnabled") as? Bool ?? true
        screenFlashEnabled = defaults.bool(forKey: "macamera.screenFlashEnabled")

        let defaultFolder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MACamera", isDirectory: true)
        saveFolderURL = defaultFolder
        if let bookmarkData = defaults.data(forKey: "macamera.saveFolderBookmark") {
            var isStale = false
            if let restored = try? URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) {
                hasSecurityScope = restored.startAccessingSecurityScopedResource()
                saveFolderURL = restored
            }
        }

        wireEngineCallbacks()
        observeDeviceChanges()
        pushSettings()
    }

    private func savePref(_ key: String, _ value: Any) {
        defaults.set(value, forKey: "macamera.\(key)")
    }

    private func wireEngineCallbacks() {
        engine.onPreviewFrame = { [weak self] cgImage in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.previewSurface.display(cgImage)
                if !self.hasFirstFrame {
                    self.hasFirstFrame = true
                    self.cameraError = nil
                    self.cancelFrameWatchdog()
                }
                let newSize = CGSize(width: cgImage.width, height: cgImage.height)
                if self.previewSize != newSize {
                    self.previewSize = newSize
                }
            }
        }

        engine.onSessionError = { [weak self] message in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.cancelFrameWatchdog()
                self.hasFirstFrame = false
                self.cameraError = message
            }
        }

        engine.onWarning = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.showStatus(message)
            }
        }

        engine.onFilterThumbnails = { [weak self] thumbs in
            Task { @MainActor [weak self] in
                self?.filterThumbnails = thumbs
            }
        }

        engine.onRecordingDuration = { [weak self] elapsed in
            Task { @MainActor [weak self] in
                self?.recordingDuration = elapsed
            }
        }

        engine.onRecordingFinished = { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRecording = false
                self.isPaused = false
                self.recordingDuration = 0
                switch result {
                case .success(let url):
                    self.showStatus("Video kaydedildi: \(url.lastPathComponent)")
                    self.playSound("Glass")
                    self.refreshMediaLibraryAsync()
                case .failure(let error):
                    self.showStatus("Video hatası: \(error.localizedDescription)")
                }
            }
        }

        engine.onPhotoFinished = { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch result {
                case .success(let url):
                    self.showStatus("Kaydedildi: \(url.lastPathComponent)")
                    self.refreshMediaLibraryAsync()
                case .failure(let error):
                    self.showStatus("Fotoğraf hatası: \(error.localizedDescription)")
                }
            }
        }
    }

    private func observeDeviceChanges() {
        NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let needsRecovery = !self.hasFirstFrame
                self.refreshDevicesAsync(autoSwitchIfNeeded: needsRecovery, restartIfNoFrame: needsRecovery)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshDevicesAsync(autoSwitchIfNeeded: true, restartIfNoFrame: true)
            }
            .store(in: &cancellables)
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        cameraError = nil
        refreshMediaLibraryAsync()

        let videoStatus = AVCaptureDevice.authorizationStatus(for: .video)
        switch videoStatus {
        case .authorized:
            cameraAuthorized = true
            permissionDenied = false
            refreshDevicesAsync(autoSwitchIfNeeded: false)
            startEngineImmediatelyThenCheckAudio()
        case .notDetermined:
            guard !isRequestingVideoPermission else { return }
            isRequestingVideoPermission = true
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isRequestingVideoPermission = false
                    self.cameraAuthorized = granted
                    self.permissionDenied = !granted
                    guard granted, self.hasStarted else { return }
                    self.startEngineImmediatelyThenCheckAudio()
                    self.refreshDevicesAsync(autoSwitchIfNeeded: false)
                }
            }
        default:
            cameraAuthorized = false
            permissionDenied = true
        }
    }

    private func startEngineImmediatelyThenCheckAudio() {
        let audioStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        let wantsAudio = recordAudio
        let audioReady = wantsAudio && (audioStatus == .authorized)

        hasFirstFrame = false
        cameraError = nil
        engine.start(
            cameraID: selectedCameraID,
            micID: selectedMicID,
            quality: videoQuality,
            fps: targetFPS,
            includeAudioInput: audioReady
        )
        startFrameWatchdog(resetRetry: true)

        if wantsAudio {
            if audioStatus == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                    Task { @MainActor [weak self] in
                        guard let self, self.hasStarted else { return }
                        if granted {
                            self.engine.ensureAudioInput(micID: self.selectedMicID)
                            self.refreshDevicesAsync(autoSwitchIfNeeded: false)
                        } else {
                            self.recordAudio = false
                            self.showStatus("Mikrofon izni kapalı — sessiz kayıt yapılacak.")
                        }
                    }
                }
            } else if audioStatus != .authorized {
                recordAudio = false
            }
        }
    }

    private func handleRecordAudioEnabled() {
        guard hasStarted, cameraAuthorized else { return }
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            if selectedMicID == nil {
                selectedMicID = availableMics.first?.id
            }
            engine.ensureAudioInput(micID: selectedMicID)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if granted {
                        if self.selectedMicID == nil {
                            self.selectedMicID = self.availableMics.first?.id
                        }
                        self.engine.ensureAudioInput(micID: self.selectedMicID)
                        self.refreshDevicesAsync(autoSwitchIfNeeded: false)
                    } else {
                        self.recordAudio = false
                        self.showStatus("Mikrofon izni kapalı — sessiz kayıt yapılacak.")
                    }
                }
            }
        default:
            recordAudio = false
            showStatus("Mikrofon izni kapalı — Sistem Ayarları'ndan açabilirsin.")
        }
    }

    func stop() {
        hasStarted = false
        hasFirstFrame = false
        cancelCountdown()
        cancelFrameWatchdog()
        engine.stop()
    }

    func retryCamera() {
        guard cameraAuthorized, !permissionDenied else { return }
        cameraError = nil
        hasFirstFrame = false
        let audioReady = recordAudio && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        engine.restart(
            cameraID: selectedCameraID,
            micID: selectedMicID,
            quality: videoQuality,
            fps: targetFPS,
            includeAudioInput: audioReady,
            fallbackToSafeFormat: false
        )
        startFrameWatchdog(resetRetry: true)
    }

    private func startFrameWatchdog(resetRetry: Bool) {
        frameWatchdogTask?.cancel()
        if resetRetry { autoRetryUsed = false }
        frameWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            guard !Task.isCancelled, let self else { return }
            guard self.hasStarted, self.cameraAuthorized, !self.permissionDenied, !self.hasFirstFrame else { return }
            if !self.autoRetryUsed {
                self.autoRetryUsed = true
                self.showStatus("Kamera yeniden başlatılıyor…")
                let audioReady = self.recordAudio && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
                self.engine.restart(
                    cameraID: self.selectedCameraID,
                    micID: self.selectedMicID,
                    quality: self.videoQuality,
                    fps: self.targetFPS,
                    includeAudioInput: audioReady,
                    fallbackToSafeFormat: true
                )
                self.startFrameWatchdog(resetRetry: false)
            } else if self.cameraError == nil {
                self.cameraError = "Kameradan görüntü alınamadı. Başka bir uygulama kamerayı kullanıyor olabilir veya bağlantı kopmuş olabilir."
            }
        }
    }

    private func cancelFrameWatchdog() {
        frameWatchdogTask?.cancel()
        frameWatchdogTask = nil
    }

    func refreshDevicesAsync(autoSwitchIfNeeded: Bool, restartIfNoFrame: Bool = false) {
        Task.detached(priority: .userInitiated) {
            let cams = CaptureEngine.videoDeviceInfos()
            let mics = CaptureEngine.audioDeviceInfos()
            let defaultCamID = AVCaptureDevice.default(for: .video)?.uniqueID
            let defaultMicID = AVCaptureDevice.default(for: .audio)?.uniqueID

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.availableCameras = cams
                self.availableMics = mics

                if cams.isEmpty {
                    if self.cameraAuthorized && autoSwitchIfNeeded {
                        self.cancelFrameWatchdog()
                        self.hasFirstFrame = false
                        self.cameraError = "Bağlı kamera bulunamadı. Bir kamera bağlayıp tekrar dene."
                    }
                } else if self.selectedCameraID == nil || !cams.contains(where: { $0.id == self.selectedCameraID }) {
                    let previous = self.selectedCameraID
                    let newCam = defaultCamID ?? cams.first?.id
                    self.selectedCameraID = newCam
                    if autoSwitchIfNeeded, previous != newCam, let newCam, self.cameraAuthorized {
                        self.cameraError = nil
                        self.startFrameWatchdog(resetRetry: true)
                        self.engine.switchCamera(to: newCam, fps: self.targetFPS)
                    }
                } else if restartIfNoFrame, self.cameraAuthorized, !self.hasFirstFrame, let activeCam = self.selectedCameraID {
                    self.cameraError = nil
                    self.startFrameWatchdog(resetRetry: false)
                    let audioReady = self.recordAudio && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
                    self.engine.startIfNeeded(
                        cameraID: activeCam,
                        micID: self.selectedMicID,
                        quality: self.videoQuality,
                        fps: self.targetFPS,
                        includeAudioInput: audioReady
                    )
                }

                if let micID = self.selectedMicID, !mics.contains(where: { $0.id == micID }) {
                    self.selectedMicID = defaultMicID ?? mics.first?.id
                    if autoSwitchIfNeeded && self.cameraAuthorized {
                        self.engine.switchMicrophone(to: self.selectedMicID)
                    }
                } else if self.selectedMicID == nil && self.recordAudio && !mics.isEmpty {
                    self.selectedMicID = defaultMicID ?? mics.first?.id
                }
            }
        }
    }

    func selectCamera(_ id: String) {
        if selectedCameraID == id && (!hasFirstFrame || cameraError != nil) {
            retryCamera()
            return
        }
        selectedCameraID = id
        cameraError = nil
        hasFirstFrame = false
        startFrameWatchdog(resetRetry: true)
        engine.switchCamera(to: id, fps: targetFPS)
    }

    func selectMic(_ id: String?) {
        selectedMicID = id
        recordAudio = (id != nil)
        if id == nil || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
            engine.switchMicrophone(to: id)
        }
    }

    func toggleMirror() {
        isMirrored.toggle()
        showStatus(isMirrored ? "Aynalama açık" : "Aynalama kapalı")
    }

    func rotateClockwise() {
        rotationDegrees = (rotationDegrees + 90) % 360
    }

    func resetColorAdjustments() {
        exposure = 0.0
        contrast = 1.0
        saturation = 1.0
        warmth = 0.0
    }

    func cycleResolutionPreset() {
        guard !isRecording else { return }
        switch (videoQuality, targetFPS) {
        case (.hd720, 30):
            videoQuality = .hd1080; targetFPS = 30
        case (.hd1080, 30):
            videoQuality = .hd1080; targetFPS = 60
        case (.hd1080, 60):
            videoQuality = .max; targetFPS = 30
        default:
            videoQuality = .hd720; targetFPS = 30
        }
        showStatus("\(videoQuality.shortBadge) • \(targetFPS) FPS")
    }

    private func pushSettings() {
        engine.updateSettings(
            ProcessingSettings(
                isMirrored: isMirrored,
                mirrorCapturedOutput: mirrorCapturedOutput,
                flipVertical: flipVertical,
                rotationDegrees: rotationDegrees,
                aspectRatio: aspectRatio,
                zoomFactor: zoomFactor,
                filter: selectedFilter,
                exposure: exposure,
                contrast: contrast,
                saturation: saturation,
                warmth: warmth
            )
        )
    }

    // MARK: Capture Actions

    func handlePrimaryAction() {
        if countdownRemaining > 0 {
            cancelCountdown()
            showStatus("Zamanlayıcı iptal edildi")
            return
        }

        if isRecording {
            stopRecording()
            return
        }

        if timerDuration > 0 {
            startCountdown { [weak self] in
                guard let self else { return }
                if self.mode == .photo {
                    self.performPhotoCapture(forceVideoFrame: false)
                } else {
                    self.beginRecording()
                }
            }
        } else {
            if mode == .photo {
                performPhotoCapture(forceVideoFrame: false)
            } else {
                beginRecording()
            }
        }
    }

    func takeSnapshotDuringRecording() {
        performPhotoCapture(forceVideoFrame: true)
    }

    private func startCountdown(completion: @escaping @MainActor () -> Void) {
        cancelCountdown()
        countdownRemaining = timerDuration
        playSound("Tink")
        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.countdownRemaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                if self.countdownRemaining > 1 {
                    self.countdownRemaining -= 1
                    self.playSound("Tink")
                } else {
                    self.countdownRemaining = 0
                    self.countdownTask = nil
                    completion()
                    return
                }
            }
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemaining = 0
    }

    private func performPhotoCapture(forceVideoFrame: Bool) {
        let url = nextSaveURL(ext: photoFormat.fileExtension)
        if screenFlashEnabled && !forceVideoFrame {
            withAnimation(.easeIn(duration: 0.06)) { showFlashOverlay = true }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(80))
                guard let self else { return }
                self.playSound("Pop")
                self.engine.capturePhoto(to: url, format: self.photoFormat, quality: self.jpegQuality, forceVideoFrame: forceVideoFrame)
                withAnimation(.easeOut(duration: 0.25)) { self.showFlashOverlay = false }
            }
        } else {
            playSound("Pop")
            engine.capturePhoto(to: url, format: photoFormat, quality: jpegQuality, forceVideoFrame: forceVideoFrame)
        }
    }

    private func beginRecording() {
        let url = nextSaveURL(ext: "mov")
        let includeAudio = recordAudio && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        isRecording = true
        isPaused = false
        recordingDuration = 0
        playSound("Tink")
        engine.startRecording(to: url, includeAudio: includeAudio)
        showStatus("Kayıt başladı")
    }

    func togglePauseRecording() {
        guard isRecording else { return }
        if isPaused {
            engine.resumeRecording()
            isPaused = false
            showStatus("Kayıt devam ediyor")
        } else {
            engine.pauseRecording()
            isPaused = true
            showStatus("Kayıt duraklatıldı")
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        engine.stopRecordingIfNeeded()
    }

    // MARK: Storage & Library

    func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.title = "Kayıt Klasörünü Seç"
        panel.message = "Çekilen fotoğraf ve videolar bu klasöre kaydedilecek."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = saveFolderURL

        if panel.runModal() == .OK, let url = panel.url {
            if hasSecurityScope {
                saveFolderURL.stopAccessingSecurityScopedResource()
                hasSecurityScope = false
            }
            if let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                defaults.set(bookmark, forKey: "macamera.saveFolderBookmark")
            }
            hasSecurityScope = url.startAccessingSecurityScopedResource()
            saveFolderURL = url
            refreshMediaLibraryAsync()
            showStatus("Klasör güncellendi: \(url.lastPathComponent)")
        }
    }

    func openSaveFolder() {
        try? FileManager.default.createDirectory(at: saveFolderURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(saveFolderURL)
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated private static func scanFolder(_ folderURL: URL) -> [CapturedMediaItem] {
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let allowed = Set(["jpg", "jpeg", "heic", "png", "mov", "mp4"])
        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []

        return urls.compactMap { url in
            let ext = url.pathExtension.lowercased()
            guard allowed.contains(ext) else { return nil }
            let values = try? url.resourceValues(forKeys: Set(keys))
            let size = Int64(values?.fileSize ?? 0)
            let date = values?.creationDate ?? values?.contentModificationDate ?? .distantPast
            return CapturedMediaItem(
                id: url,
                url: url,
                isVideo: ext == "mov" || ext == "mp4",
                date: date,
                fileSize: size
            )
        }
        .sorted { $0.date > $1.date }
    }

    func refreshMediaLibraryAsync() {
        let folder = saveFolderURL
        Task.detached(priority: .utility) {
            let items = Self.scanFolder(folder)
            var thumbCG: CGImage?
            if let first = items.first {
                if !first.isVideo {
                    thumbCG = ImageThumbnailLoader.loadCGImage(from: first.url, maxPixelSize: 160)
                } else {
                    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: first.url))
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: 240, height: 240)
                    thumbCG = try? await generator.image(at: .zero).image
                }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.recentItems = items
                self.latestThumbnail = thumbCG.map { NSImage(cgImage: $0, size: .zero) }
            }
        }
    }

    @discardableResult
    func refreshMediaLibrary() -> [CapturedMediaItem] {
        let items = Self.scanFolder(saveFolderURL)
        recentItems = items
        refreshMediaLibraryAsync()
        return items
    }

    func deleteItem(_ item: CapturedMediaItem) {
        try? FileManager.default.removeItem(at: item.url)
        refreshMediaLibraryAsync()
        showStatus("Silindi: \(item.url.lastPathComponent)")
    }

    func editedOutputURL(for sourceURL: URL, ext: String) -> URL {
        let folder = sourceURL.deletingLastPathComponent()
        let rawName = sourceURL.deletingPathExtension().lastPathComponent
        let base = rawName.hasSuffix("_duzenlendi") ? rawName : "\(rawName)_duzenlendi"
        var candidate = folder.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base)_\(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    private func nextSaveURL(ext: String) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let base = "MACamera_\(formatter.string(from: Date()))"
        var candidate = saveFolderURL.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = saveFolderURL.appendingPathComponent("\(base)_\(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    private func playSound(_ name: String) {
        guard soundEnabled else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }

    func showStatus(_ text: String) {
        statusClearTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            statusMessage = text
        }
        statusClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2800))
            guard !Task.isCancelled, let self, self.statusMessage == text else { return }
            withAnimation(.easeIn(duration: 0.25)) {
                self.statusMessage = nil
            }
        }
    }

    var formattedDuration: String {
        let total = Int(recordingDuration)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

// MARK: - iOS Semicircular Zoom Arc Dial

struct ZoomArcDial: View {
    @Binding var zoom: Double
    let onDragStart: () -> Void
    let onDragEnd: () -> Void
    let onClose: () -> Void

    @State private var dragBaseZoom: Double?

    private let minZoom: Double = 1.0
    private let maxZoom: Double = 4.0
    private let degreesPerUnit: Double = 26.0
    private let arcRadius: CGFloat = 172

    var body: some View {
        AdaptiveGlassContainer(spacing: 12) {
            VStack(spacing: 6) {
                Button(action: onClose) {
                    Text(String(format: "%.1f×", zoom))
                        .font(.system(size: 13.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.iosYellow)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .adaptiveGlass(
                            shape: .capsule,
                            interactive: true,
                            clear: true,
                            fallbackFill: .black.opacity(0.76),
                            fallbackStroke: Color.iosYellow.opacity(0.55)
                        )
                }
                .buttonStyle(.plain)

                Canvas { context, size in
                    let cx = size.width / 2
                    let cy = arcRadius + 14
                    let outerRadius = arcRadius + 12

                    let domePath = Path { p in
                        p.addArc(
                            center: CGPoint(x: cx, y: cy),
                            radius: outerRadius,
                            startAngle: .degrees(-148),
                            endAngle: .degrees(-32),
                            clockwise: false
                        )
                        p.closeSubpath()
                    }
                    if !usesLiquidGlass {
                        context.fill(domePath, with: .color(.black.opacity(0.72)))
                        context.stroke(domePath, with: .color(.white.opacity(0.22)), lineWidth: 0.9)
                    } else {
                        context.fill(domePath, with: .color(.black.opacity(0.26)))
                    }

                    for step in 0...30 {
                        let value = minZoom + Double(step) * 0.1
                        let deg = (value - zoom) * degreesPerUnit
                        if abs(deg) > 54 { continue }

                        let alpha = min(1.0, max(0.0, (54.0 - abs(deg)) / 16.0))
                        let rad = deg * .pi / 180.0
                        let ux = CGFloat(sin(rad))
                        let uy = CGFloat(-cos(rad))

                        let isInteger = (step % 10 == 0)
                        let isHalf = (step % 5 == 0)
                        let tickLen: CGFloat = isInteger ? 15 : (isHalf ? 11 : 6)
                        let lineWidth: CGFloat = isInteger ? 2.0 : (isHalf ? 1.4 : 0.9)

                        let p1 = CGPoint(x: cx + arcRadius * ux, y: cy + arcRadius * uy)
                        let p2 = CGPoint(x: cx + (arcRadius - tickLen) * ux, y: cy + (arcRadius - tickLen) * uy)

                        var tick = Path()
                        tick.move(to: p1)
                        tick.addLine(to: p2)

                        let tickColor: Color = isInteger
                            ? .white.opacity(0.96 * alpha)
                            : .white.opacity((isHalf ? 0.72 : 0.42) * alpha)
                        context.stroke(tick, with: .color(tickColor), lineWidth: lineWidth)

                        if isInteger {
                            let labelRadius = arcRadius - 29
                            let lp = CGPoint(x: cx + labelRadius * ux, y: cy + labelRadius * uy)
                            let isNear = abs(value - zoom) < 0.12
                            context.drawLayer { layer in
                                layer.translateBy(x: lp.x, y: lp.y)
                                layer.rotate(by: .degrees(deg))
                                layer.opacity = alpha
                                let text = Text("\(Int(value.rounded()))×")
                                    .font(.system(size: 11, weight: isNear ? .bold : .medium))
                                    .foregroundColor(isNear ? Color.iosYellow : .white)
                                layer.draw(text, at: .zero)
                            }
                        }
                    }

                    var needle = Path()
                    needle.move(to: CGPoint(x: cx, y: cy - arcRadius - 6))
                    needle.addLine(to: CGPoint(x: cx, y: cy - arcRadius + 19))
                    context.stroke(needle, with: .color(Color.iosYellow), lineWidth: 2.5)
                }
                .frame(width: 344, height: 102)
                .modifier(ZoomDialGlassModifier(arcRadius: arcRadius))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragBaseZoom == nil {
                                dragBaseZoom = zoom
                                onDragStart()
                            }
                            let base = dragBaseZoom ?? zoom
                            let delta = -Double(value.translation.width) / 105.0
                            zoom = min(max(base + delta, minZoom), maxZoom)
                        }
                        .onEnded { _ in
                            dragBaseZoom = nil
                            onDragEnd()
                        }
                )
            }
        }
    }
}

private struct ZoomArcDomeShape: Shape {
    let arcRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let cx = rect.width / 2
        let cy = arcRadius + 14
        let outerRadius = arcRadius + 12
        var p = Path()
        p.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: outerRadius,
            startAngle: .degrees(-148),
            endAngle: .degrees(-32),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}

private struct ZoomDialGlassModifier: ViewModifier {
    let arcRadius: CGFloat

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.clear, in: ZoomArcDomeShape(arcRadius: arcRadius))
        } else {
            content
        }
    }
}

// MARK: - Main View (iOS Camera + Tahoe Liquid Glass)

struct ContentView: View {
    @StateObject private var vm = CameraViewModel()
    @State private var pinchBaseZoom: Double = 1.0
    @State private var shutterPressed = false
    @State private var recordingPulse = false

    @State private var showZoomDial = false
    @State private var zoomHoldStart: Double = 1.0
    @State private var zoomGestureActive = false
    @State private var zoomHoldTask: Task<Void, Never>?
    @State private var zoomDismissTask: Task<Void, Never>?

    private var fillLightTint: Color {
        Color(
            red: 1.0,
            green: 1.0 - vm.fillLightWarmth * 0.16,
            blue: 1.0 - vm.fillLightWarmth * 0.42
        )
    }

    private var fillLightBorderWidth: CGFloat {
        CGFloat(28 + 40 * vm.fillLightIntensity)
    }

    var body: some View {
        let _ = vm.appLanguage
        ZStack {
            if vm.fillLightEnabled {
                fillLightTint
                    .opacity(0.62 + 0.38 * vm.fillLightIntensity)
                    .ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }

            HStack(spacing: 0) {
                if usesLiquidGlass {
                    tahoeCameraStage
                } else {
                    classicCameraStage
                }

                if vm.showInspector {
                    inspectorSidebar
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: vm.fillLightEnabled ? 18 : 0, style: .continuous))
            .overlay {
                if vm.fillLightEnabled {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(fillLightTint.opacity(0.55 * vm.fillLightIntensity), lineWidth: 10)
                        .blur(radius: 10)
                        .allowsHitTesting(false)
                }
            }
            .padding(vm.fillLightEnabled ? fillLightBorderWidth : 0)
        }
        .frame(minWidth: 820, minHeight: 580)
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.2), value: vm.fillLightEnabled)
        .animation(.spring(response: 0.28, dampingFraction: 0.88), value: vm.showInspector)
        .animation(.spring(response: 0.26, dampingFraction: 0.86), value: vm.showFilters)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: vm.showQuickDrawer)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: showZoomDial)
        .onChange(of: vm.isRecording) { _, recording in
            if recording {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                    recordingPulse = true
                }
            } else {
                recordingPulse = false
            }
        }
        .onAppear { vm.start() }
        .onDisappear {
            zoomHoldTask?.cancel()
            zoomDismissTask?.cancel()
            vm.stop()
        }
        .sheet(isPresented: $vm.showGallery) {
            GallerySheet(vm: vm)
        }
        .background(keyboardShortcutsLayer)
    }

    // Tahoe: Kamera görüntüsü tam ekran, kontroller üstünde yüzen Liquid Glass
    private var tahoeCameraStage: some View {
        ZStack {
            cameraViewfinder
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 8) {
                iosTopBar
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                if vm.showQuickDrawer {
                    iosQuickDrawer
                        .padding(.horizontal, 16)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Spacer()

                if vm.showFilters {
                    iosFilterStrip
                        .padding(.vertical, 8)
                        .adaptiveGlass(shape: .roundedRect(20), clear: true)
                        .padding(.horizontal, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                iosBottomDeck
                    .padding(.bottom, 10)
            }
        }
    }

    // macOS 15 ve öncesi: klasik koyu şeritli düzen
    private var classicCameraStage: some View {
        VStack(spacing: 0) {
            iosTopBar
                .padding(.horizontal, 18)
                .frame(height: 52)
                .background(Color.black)

            if vm.showQuickDrawer {
                iosQuickDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            cameraViewfinder
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if vm.showFilters {
                iosFilterStrip
                    .padding(.vertical, 8)
                    .background(Color.black)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            iosBottomDeck
                .background(Color.black)
        }
    }

    // MARK: iOS / Tahoe Top Bar

    private var iosTopBar: some View {
        AdaptiveGlassContainer(spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        vm.fillLightEnabled.toggle()
                    } label: {
                        Image(systemName: vm.fillLightEnabled ? "sun.max.circle.fill" : "sun.max.circle")
                            .font(.system(size: 18))
                            .foregroundStyle(vm.fillLightEnabled ? Color.iosYellow : .white.opacity(0.92))
                            .frame(width: 34, height: 34)
                            .adaptiveGlass(
                                shape: .circle,
                                tint: vm.fillLightEnabled ? Color.iosYellow.opacity(0.28) : nil,
                                interactive: true,
                                clear: true,
                                fallbackFill: .clear
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Ekran Spot / Dolgu Işığı (⇧⌘L)")

                    Menu {
                        ForEach(vm.availableCameras) { cam in
                            Button {
                                vm.selectCamera(cam.id)
                            } label: {
                                HStack {
                                    Text(cam.name)
                                    if vm.selectedCameraID == cam.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("Listeyi Yenile") {
                            vm.refreshDevicesAsync(autoSwitchIfNeeded: false)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "video.fill")
                                .font(.system(size: 11))
                            Text(activeCameraName)
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                                .frame(maxWidth: 140)
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .adaptiveGlass(
                            shape: .capsule,
                            interactive: true,
                            clear: true,
                            fallbackFill: .white.opacity(0.12)
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(vm.isRecording)
                }

                Spacer()

                if vm.isRecording {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.isPaused ? Color.black : Color.white)
                            .frame(width: 7, height: 7)
                            .opacity(vm.isPaused ? 1.0 : (recordingPulse ? 0.35 : 1.0))
                        Text(vm.isPaused ? "DURAKLATILDI" : vm.formattedDuration)
                            .font(.system(size: 12.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(vm.isPaused ? .black : .white)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .adaptiveGlass(
                        shape: .capsule,
                        tint: vm.isPaused ? Color.iosYellow.opacity(0.85) : Color.iosRed.opacity(0.88),
                        fallbackFill: vm.isPaused ? Color.iosYellow : Color.iosRed
                    )
                } else {
                    Button {
                        vm.showQuickDrawer.toggle()
                    } label: {
                        Image(systemName: vm.showQuickDrawer ? "chevron.down" : "chevron.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 32, height: 32)
                            .adaptiveGlass(
                                shape: .circle,
                                tint: vm.showQuickDrawer ? Color.iosYellow.opacity(0.24) : nil,
                                interactive: true,
                                clear: true,
                                fallbackFill: .white.opacity(0.14)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Hızlı Kontroller")
                }

                Spacer()

                HStack(spacing: 10) {
                    Button {
                        vm.cycleResolutionPreset()
                    } label: {
                        Text("\(vm.videoQuality.shortBadge) • \(vm.targetFPS)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.95))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .adaptiveGlass(
                                shape: .capsule,
                                interactive: true,
                                clear: true,
                                fallbackFill: .clear,
                                fallbackStroke: .white.opacity(0.35)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.isRecording)
                    .help("Çözünürlük ve FPS değiştir (Canlı: \(Int(vm.previewSize.width))×\(Int(vm.previewSize.height)))")

                    Button {
                        vm.showInspector.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(vm.showInspector ? Color.iosYellow : .white.opacity(0.92))
                            .frame(width: 34, height: 34)
                            .adaptiveGlass(
                                shape: .circle,
                                tint: vm.showInspector ? Color.iosYellow.opacity(0.26) : nil,
                                interactive: true,
                                clear: true,
                                fallbackFill: vm.showInspector ? .white.opacity(0.16) : .clear
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Detaylı Ayarlar (⌘I)")
                }
            }
        }
    }

    // MARK: iOS Quick Drawer

    private var iosQuickDrawer: some View {
        AdaptiveGlassContainer(spacing: 8) {
            HStack(spacing: 10) {
                Menu {
                    Button {
                        vm.selectMic(nil)
                    } label: {
                        HStack {
                            Text("Sessiz")
                            if vm.selectedMicID == nil || !vm.recordAudio { Image(systemName: "checkmark") }
                        }
                    }
                    Divider()
                    ForEach(vm.availableMics) { mic in
                        Button {
                            vm.selectMic(mic.id)
                        } label: {
                            HStack {
                                Text(mic.name)
                                if vm.selectedMicID == mic.id && vm.recordAudio { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    quickPill(
                        icon: (vm.recordAudio && vm.selectedMicID != nil) ? "mic.fill" : "mic.slash.fill",
                        label: (vm.recordAudio && vm.selectedMicID != nil) ? "Ses Açık" : "Sessiz",
                        active: vm.recordAudio && vm.selectedMicID != nil
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(vm.isRecording)

                Menu {
                    ForEach(AspectRatioOption.allCases) { opt in
                        Button {
                            vm.aspectRatio = opt
                        } label: {
                            HStack {
                                Text(opt.title)
                                if vm.aspectRatio == opt { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    quickPill(icon: "aspectratio", label: vm.aspectRatio.title, active: vm.aspectRatio != .original)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(vm.isRecording)

                Button {
                    vm.gridMode = vm.gridMode.next
                    vm.showStatus("Izgara: \(vm.gridMode.title)")
                } label: {
                    quickPill(icon: "grid", label: vm.gridMode == .none ? "Izgara" : vm.gridMode.title, active: vm.gridMode != .none)
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach([0, 3, 5, 10], id: \.self) { sec in
                        Button {
                            vm.timerDuration = sec
                        } label: {
                            HStack {
                                Text(sec == 0 ? "Kapalı" : "\(sec) saniye")
                                if vm.timerDuration == sec { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    quickPill(icon: "timer", label: vm.timerDuration == 0 ? "Sayaç" : "\(vm.timerDuration)s", active: vm.timerDuration > 0)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    vm.showFilters.toggle()
                } label: {
                    quickPill(icon: "camera.filters", label: vm.selectedFilter == .none ? "Filtre" : vm.selectedFilter.title, active: vm.showFilters || vm.selectedFilter != .none)
                }
                .buttonStyle(.plain)

                Button {
                    vm.openSaveFolder()
                } label: {
                    quickPill(icon: "folder", label: "Klasör", active: false)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, usesLiquidGlass ? 4 : 8)
            .frame(maxWidth: .infinity)
            .background(usesLiquidGlass ? Color.clear : Color.black.opacity(0.95))
        }
    }

    private func quickPill(icon: String, label: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(label)
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(active ? Color.iosYellow : .white.opacity(0.94))
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .adaptiveGlass(
            shape: .capsule,
            tint: active ? Color.iosYellow.opacity(0.24) : nil,
            interactive: true,
            clear: true,
            fallbackFill: active ? Color.iosYellow.opacity(0.16) : Color.white.opacity(0.1)
        )
    }

    // MARK: Viewfinder

    private var cameraViewfinder: some View {
        ZStack {
            if vm.permissionDenied {
                permissionDeniedView
            } else {
                LivePreviewView(surface: vm.previewSurface)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            vm.zoomFactor = 1.0
                            pinchBaseZoom = 1.0
                        }
                    }
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                vm.zoomFactor = pinchBaseZoom * Double(value)
                            }
                            .onEnded { _ in
                                pinchBaseZoom = vm.zoomFactor
                            }
                    )

                if let error = vm.cameraError {
                    VStack(spacing: 12) {
                        Image(systemName: "video.slash.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary)
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 340)
                        HStack(spacing: 10) {
                            Button("Tekrar Dene") {
                                vm.retryCamera()
                            }
                            .adaptiveProminentButtonStyle()

                            Button("Ayarları Aç") {
                                vm.openPrivacySettings()
                            }
                            .controlSize(.regular)
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.88))
                } else if !vm.hasFirstFrame {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Kamera hazırlanıyor…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .adaptiveGlass(shape: .roundedRect(16), clear: true, fallbackFill: .clear)
                    .allowsHitTesting(false)
                }

                if vm.gridMode != .none {
                    GeometryReader { geo in
                        let rect = aspectFitRect(imageSize: vm.previewSize, in: geo.size)
                        GridOverlay(mode: vm.gridMode)
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                    }
                    .allowsHitTesting(false)
                }

                if vm.showFlashOverlay {
                    Color.white
                        .opacity(0.94)
                        .allowsHitTesting(false)
                }

                if vm.countdownRemaining > 0 {
                    Text("\(vm.countdownRemaining)")
                        .font(.system(size: 84, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(width: 148, height: 148)
                        .adaptiveGlass(
                            shape: .circle,
                            clear: false,
                            fallbackFill: .black.opacity(0.45),
                            fallbackStroke: .white.opacity(0.25)
                        )
                        .transition(.scale.combined(with: .opacity))
                }

                VStack {
                    if let status = vm.statusMessage {
                        Text(status)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .adaptiveGlass(
                                shape: .capsule,
                                clear: true,
                                fallbackFill: .black.opacity(0.65)
                            )
                            .padding(.top, usesLiquidGlass ? (vm.showQuickDrawer ? 104 : 62) : 12)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    Spacer()

                    if vm.cameraError == nil {
                        let bottomInset: CGFloat = usesLiquidGlass
                            ? (vm.showFilters ? 236 : 148)
                            : 14
                        if showZoomDial {
                            ZoomArcDial(
                                zoom: Binding(
                                    get: { vm.zoomFactor },
                                    set: {
                                        vm.zoomFactor = $0
                                        pinchBaseZoom = vm.zoomFactor
                                    }
                                ),
                                onDragStart: { zoomDismissTask?.cancel() },
                                onDragEnd: { scheduleZoomDialDismiss() },
                                onClose: {
                                    zoomDismissTask?.cancel()
                                    showZoomDial = false
                                }
                            )
                            .padding(.bottom, usesLiquidGlass ? (bottomInset - 6) : 6)
                            .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                        } else {
                            zoomPresetCapsule
                                .padding(.bottom, bottomInset)
                                .transition(.opacity)
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: usesLiquidGlass ? (vm.fillLightEnabled ? 18 : 0) : 12, style: .continuous))
        .padding(.horizontal, usesLiquidGlass ? 0 : 6)
    }

    private var zoomPresetCapsule: some View {
        AdaptiveGlassContainer(spacing: 4) {
            HStack(spacing: 6) {
                ForEach([1.0, 1.5, 2.0, 3.0], id: \.self) { level in
                    let selected = abs(vm.zoomFactor - level) < 0.12
                    let labelText: String = {
                        if level == floor(level) {
                            return selected ? "\(Int(level))×" : "\(Int(level))"
                        }
                        return selected ? String(format: "%.1f×", level) : String(format: "%.1f", level)
                    }()

                    Text(labelText)
                        .font(.system(size: selected ? 11.5 : 10.5, weight: selected ? .bold : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(selected ? Color.iosYellow : .white)
                        .frame(width: selected ? 34 : 28, height: selected ? 34 : 28)
                        .background(
                            usesLiquidGlass
                                ? Color.black.opacity(selected ? 0.35 : 0.0)
                                : Color.black.opacity(selected ? 0.65 : 0.35),
                            in: Circle()
                        )
                        .overlay(Circle().stroke(selected ? Color.iosYellow.opacity(0.45) : .clear, lineWidth: 1))
                        .contentShape(Circle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if !zoomGestureActive {
                                        zoomGestureActive = true
                                        zoomHoldStart = vm.zoomFactor
                                        zoomDismissTask?.cancel()
                                        zoomHoldTask?.cancel()
                                        zoomHoldTask = Task { @MainActor in
                                            try? await Task.sleep(for: .milliseconds(200))
                                            if !Task.isCancelled && zoomGestureActive && !showZoomDial {
                                                showZoomDial = true
                                            }
                                        }
                                    }

                                    if abs(value.translation.width) > 6 {
                                        zoomHoldTask?.cancel()
                                        if !showZoomDial {
                                            showZoomDial = true
                                        }
                                        let delta = -Double(value.translation.width) / 105.0
                                        let updated = min(max(zoomHoldStart + delta, 1.0), 4.0)
                                        vm.zoomFactor = updated
                                        pinchBaseZoom = updated
                                    }
                                }
                                .onEnded { _ in
                                    zoomHoldTask?.cancel()
                                    let dialIsOpen = showZoomDial
                                    zoomGestureActive = false
                                    if !dialIsOpen {
                                        withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) {
                                            vm.zoomFactor = level
                                            pinchBaseZoom = level
                                        }
                                    } else {
                                        scheduleZoomDialDismiss()
                                    }
                                }
                        )
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .adaptiveGlass(
                shape: .capsule,
                interactive: true,
                clear: true,
                fallbackFill: Color.black.opacity(0.32)
            )
            .help("Tıkla: hızlı zoom • Basılı tut veya sürükle: yarım daire ince zoom • Çift tık (görüntü): sıfırla")
        }
    }

    private func scheduleZoomDialDismiss() {
        zoomDismissTask?.cancel()
        zoomDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2400))
            if !Task.isCancelled && !zoomGestureActive {
                showZoomDial = false
            }
        }
    }

    // MARK: iOS Filter Strip (Ortalanmış)

    private var iosFilterStrip: some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(CameraFilter.allCases) { filter in
                        let selected = vm.selectedFilter == filter
                        Button {
                            vm.selectedFilter = filter
                        } label: {
                            VStack(spacing: 5) {
                                Group {
                                    if let thumb = vm.filterThumbnails[filter] {
                                        Image(decorative: thumb, scale: 1.0)
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        ZStack {
                                            Color.white.opacity(0.1)
                                            Image(systemName: "camera.filters")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .frame(width: 64, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(selected ? Color.iosYellow : Color.white.opacity(0.18), lineWidth: selected ? 2 : 0.75)
                                )

                                Text(filter.title)
                                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? Color.iosYellow : .white.opacity(0.88))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .frame(minWidth: geo.size.width, alignment: .center)
            }
        }
        .frame(height: 70)
    }

    // MARK: iOS / Tahoe Bottom Control Deck

    private var iosBottomDeck: some View {
        VStack(spacing: 12) {
            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(CaptureMode.allCases) { m in
                        let isSelected = vm.mode == m
                        Button {
                            if !vm.isRecording {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    vm.mode = m
                                }
                            }
                        } label: {
                            Text(m.title)
                                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                                .tracking(1.1)
                                .foregroundStyle(isSelected ? Color.iosYellow : .white.opacity(0.75))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(
                                    usesLiquidGlass && isSelected ? Color.black.opacity(0.26) : Color.clear,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.isRecording)
                    }
                }
                .padding(usesLiquidGlass ? 3 : 0)
                .adaptiveGlass(
                    shape: .capsule,
                    clear: true,
                    fallbackFill: .clear
                )
            }
            .padding(.top, usesLiquidGlass ? 0 : 12)

            ZStack {
                AdaptiveGlassContainer(spacing: 12) {
                    HStack(alignment: .center) {
                        Button {
                            vm.refreshMediaLibraryAsync()
                            vm.showGallery = true
                        } label: {
                            Group {
                                if let thumb = vm.latestThumbnail {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    Image(systemName: "photo.on.rectangle")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.88))
                                }
                            }
                            .frame(width: 50, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .adaptiveGlass(
                                shape: .roundedRect(12),
                                interactive: true,
                                clear: true,
                                fallbackFill: Color.white.opacity(0.1),
                                fallbackStroke: .white.opacity(0.24)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Galeri & Düzenleme")

                        Spacer()

                        if vm.isRecording {
                            HStack(spacing: 10) {
                                Button {
                                    vm.togglePauseRecording()
                                } label: {
                                    Image(systemName: vm.isPaused ? "play.fill" : "pause.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(vm.isPaused ? Color.iosYellow : .white)
                                        .frame(width: 46, height: 46)
                                        .adaptiveGlass(
                                            shape: .circle,
                                            tint: vm.isPaused ? Color.iosYellow.opacity(0.26) : nil,
                                            interactive: true,
                                            clear: true,
                                            fallbackFill: .white.opacity(0.14)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(vm.isPaused ? "Devam Et (⇧⌘P)" : "Duraklat (⇧⌘P)")

                                Button {
                                    vm.takeSnapshotDuringRecording()
                                } label: {
                                    Circle()
                                        .fill(.white)
                                        .frame(width: 42, height: 42)
                                        .overlay(Circle().stroke(.black.opacity(0.25), lineWidth: 2))
                                }
                                .buttonStyle(.plain)
                                .help("Kayıt Esnasında Fotoğraf Çek")
                            }
                        } else {
                            HStack(spacing: 10) {
                                Button {
                                    vm.showFilters.toggle()
                                } label: {
                                    Image(systemName: "camera.filters")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle((vm.showFilters || vm.selectedFilter != .none) ? Color.iosYellow : .white.opacity(0.9))
                                        .frame(width: 46, height: 46)
                                        .adaptiveGlass(
                                            shape: .circle,
                                            tint: (vm.showFilters || vm.selectedFilter != .none) ? Color.iosYellow.opacity(0.24) : nil,
                                            interactive: true,
                                            clear: true,
                                            fallbackFill: .white.opacity(0.11)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("Filtreler (⇧⌘F)")

                                Button {
                                    vm.toggleMirror()
                                } label: {
                                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(vm.isMirrored ? Color.iosYellow : .white)
                                        .frame(width: 50, height: 50)
                                        .adaptiveGlass(
                                            shape: .circle,
                                            tint: vm.isMirrored ? Color.iosYellow.opacity(0.24) : nil,
                                            interactive: true,
                                            clear: true,
                                            fallbackFill: vm.isMirrored ? Color.iosYellow.opacity(0.16) : Color.white.opacity(0.14),
                                            fallbackStroke: vm.isMirrored ? Color.iosYellow.opacity(0.55) : .clear
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("Kamerayı Aynala (⇧⌘M)")
                            }
                        }
                    }
                }

                Button {
                    withAnimation(.easeOut(duration: 0.08)) { shutterPressed = true }
                    vm.handlePrimaryAction()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        withAnimation(.easeOut(duration: 0.14)) { shutterPressed = false }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .stroke(.white, lineWidth: 3.5)
                            .frame(width: 72, height: 72)

                        if vm.mode == .photo {
                            Circle()
                                .fill(vm.countdownRemaining > 0 ? Color.iosYellow : Color.white)
                                .frame(width: shutterPressed ? 52 : 58, height: shutterPressed ? 52 : 58)
                        } else {
                            RoundedRectangle(cornerRadius: vm.isRecording ? 7 : 29, style: .continuous)
                                .fill(Color.iosRed)
                                .frame(width: vm.isRecording ? 28 : (shutterPressed ? 52 : 58),
                                       height: vm.isRecording ? 28 : (shutterPressed ? 52 : 58))
                                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: vm.isRecording)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(vm.mode == .photo ? "Fotoğraf Çek (Space)" : (vm.isRecording ? "Kaydı Durdur (Space)" : "Video Başlat (Space)"))
            }
            .frame(height: 76)
            .padding(.horizontal, 28)
            .padding(.bottom, usesLiquidGlass ? 6 : 16)
        }
    }

    private var activeCameraName: String {
        vm.availableCameras.first(where: { $0.id == vm.selectedCameraID })?.name ?? "Kamera"
    }

    // MARK: Right Inspector Sidebar

    private var inspectorSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Ayarlar")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Button {
                        vm.showInspector = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .adaptiveGlass(shape: .circle, interactive: true, clear: true, fallbackFill: .white.opacity(0.08))
                    }
                    .buttonStyle(.plain)
                }

                inspectorSection("Yön & Aynalama") {
                    Toggle("Yatay Aynala", isOn: $vm.isMirrored)
                    Toggle("Çekimi de Aynala", isOn: $vm.mirrorCapturedOutput)
                        .disabled(!vm.isMirrored)
                    Toggle("Dikey Çevir", isOn: $vm.flipVertical)

                    HStack {
                        Text("Döndürme")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(vm.rotationDegrees)°")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                        Button {
                            vm.rotateClockwise()
                        } label: {
                            Image(systemName: "rotate.right")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(vm.isRecording)
                    }
                }

                Divider().opacity(0.35)

                inspectorSection("Canlı Renk & Işık") {
                    sliderRow(label: "Pozlama", value: $vm.exposure, range: -2.0...2.0, format: "%+.2f")
                    sliderRow(label: "Kontrast", value: $vm.contrast, range: 0.5...1.8, format: "%.2f")
                    sliderRow(label: "Doygunluk", value: $vm.saturation, range: 0.0...2.0, format: "%.2f")
                    sliderRow(label: "Sıcaklık", value: $vm.warmth, range: -1.0...1.0, format: "%+.2f")

                    Button("Renk Ayarlarını Sıfırla") {
                        vm.resetColorAdjustments()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))
                }

                Divider().opacity(0.35)

                inspectorSection("Spot / Dolgu Işığı") {
                    Toggle("Ekran Çerçeve Işığı", isOn: $vm.fillLightEnabled)
                    if vm.fillLightEnabled {
                        sliderRow(label: "Parlaklık & Kalınlık", value: $vm.fillLightIntensity, range: 0.2...1.0, format: "%.0f%%", multiplier: 100)
                        sliderRow(label: "Renk Tonu", value: $vm.fillLightWarmth, range: 0.0...1.0, format: "%.0f%%", multiplier: 100)
                    }
                }

                Divider().opacity(0.35)

                inspectorSection("Çekim & Kalite") {
                    HStack {
                        Text("Foto Formatı")
                            .font(.system(size: 12))
                        Spacer()
                        Picker("", selection: $vm.photoFormat) {
                            ForEach(PhotoFormat.allCases) { f in
                                Text(f.title).tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 145)
                    }

                    if vm.photoFormat != .png {
                        sliderRow(label: "Kalite", value: $vm.jpegQuality, range: 0.5...1.0, format: "%.0f%%", multiplier: 100)
                    }

                    HStack {
                        Text("Video")
                            .font(.system(size: 12))
                        Spacer()
                        Picker("", selection: $vm.videoQuality) {
                            ForEach(VideoQuality.allCases) { q in
                                Text(q.title).tag(q)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        .disabled(vm.isRecording)
                    }

                    HStack {
                        Text("Kare Hızı")
                            .font(.system(size: 12))
                        Spacer()
                        Picker("", selection: $vm.targetFPS) {
                            Text("30").tag(30)
                            Text("60").tag(60)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 100)
                        .disabled(vm.isRecording)
                    }

                    Toggle("Video Sesi Kaydet", isOn: $vm.recordAudio)
                        .disabled(vm.isRecording)
                    Toggle("Fotoğraf Ekran Flaşı", isOn: $vm.screenFlashEnabled)
                    Toggle("Deklanşör Sesi", isOn: $vm.soundEnabled)
                }

                Divider().opacity(0.35)

                inspectorSection("Depolama") {
                    Text(vm.saveFolderURL.path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)

                    HStack(spacing: 8) {
                        Button("Klasör Seç…") { vm.chooseSaveFolder() }
                            .controlSize(.small)
                        Button("Finder") { vm.openSaveFolder() }
                            .controlSize(.small)
                    }
                }

                Divider().opacity(0.35)

                inspectorSection(L("Dil", "Language")) {
                    Picker("", selection: $vm.appLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            .padding(16)
        }
        .frame(width: 280)
        .adaptiveGlass(
            shape: .roundedRect(usesLiquidGlass ? 20 : 0),
            clear: false,
            fallbackFill: Color(white: 0.11)
        )
        .padding(.vertical, usesLiquidGlass ? 10 : 0)
        .padding(.trailing, usesLiquidGlass ? 10 : 0)
        .padding(.leading, usesLiquidGlass ? 8 : 0)
        .overlay(alignment: .leading) {
            if !usesLiquidGlass {
                Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
            }
        }
    }

    private func inspectorSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            content()
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.system(size: 12))
    }

    private func sliderRow(label: String, value: Binding<Double>, range: ClosedRange<Double>, format: String, multiplier: Double = 1.0) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, value.wrappedValue * multiplier))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
                .controlSize(.small)
                .tint(Color.iosYellow)
        }
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash.fill")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Kamera erişimi kapalı")
                .font(.system(size: 18, weight: .semibold))
            Text("MACamera'nın görüntü alabilmesi için Sistem Ayarları üzerinden kamera iznini açman gerekiyor.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            Button("Sistem Ayarlarını Aç") {
                vm.openPrivacySettings()
            }
            .adaptiveProminentButtonStyle()
            .controlSize(.large)
        }
        .padding(32)
    }

    private var keyboardShortcutsLayer: some View {
        Group {
            Button("") { if !vm.showGallery { vm.handlePrimaryAction() } }
                .keyboardShortcut(.space, modifiers: [])
            Button("") {
                guard !vm.showGallery else { return }
                if showZoomDial {
                    showZoomDial = false
                } else if vm.showInspector {
                    vm.showInspector = false
                } else if vm.showFilters {
                    vm.showFilters = false
                } else if vm.showQuickDrawer {
                    vm.showQuickDrawer = false
                }
            }
            .keyboardShortcut(.escape, modifiers: [])
            Button("") { vm.toggleMirror() }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            Button("") {
                vm.gridMode = vm.gridMode.next
                vm.showStatus("Izgara: \(vm.gridMode.title)")
            }
            .keyboardShortcut("g", modifiers: .command)
            Button("") { vm.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: .command)
            Button("") { vm.showFilters.toggle() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Button("") { vm.fillLightEnabled.toggle() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("") { if !vm.isRecording { vm.mode = .photo } }
                .keyboardShortcut("1", modifiers: .command)
            Button("") { if !vm.isRecording { vm.mode = .video } }
                .keyboardShortcut("2", modifiers: .command)
            Button("") { vm.zoomFactor = 1.0; pinchBaseZoom = 1.0 }
                .keyboardShortcut("0", modifiers: .command)
            Button("") { vm.zoomFactor = min(4.0, vm.zoomFactor + 0.25); pinchBaseZoom = vm.zoomFactor }
                .keyboardShortcut("=", modifiers: .command)
            Button("") { vm.zoomFactor = max(1.0, vm.zoomFactor - 0.25); pinchBaseZoom = vm.zoomFactor }
                .keyboardShortcut("-", modifiers: .command)
            Button("") { vm.togglePauseRecording() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("") { vm.openSaveFolder() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
    }
}

// MARK: - Grid Overlay

struct GridOverlay: View {
    let mode: GridMode

    var body: some View {
        Canvas { context, size in
            var path = Path()
            switch mode {
            case .none:
                break
            case .thirds:
                let x1 = size.width / 3, x2 = x1 * 2
                let y1 = size.height / 3, y2 = y1 * 2
                path.move(to: CGPoint(x: x1, y: 0)); path.addLine(to: CGPoint(x: x1, y: size.height))
                path.move(to: CGPoint(x: x2, y: 0)); path.addLine(to: CGPoint(x: x2, y: size.height))
                path.move(to: CGPoint(x: 0, y: y1)); path.addLine(to: CGPoint(x: size.width, y: y1))
                path.move(to: CGPoint(x: 0, y: y2)); path.addLine(to: CGPoint(x: size.width, y: y2))
            case .golden:
                let g1: CGFloat = 0.382, g2: CGFloat = 0.618
                path.move(to: CGPoint(x: size.width * g1, y: 0)); path.addLine(to: CGPoint(x: size.width * g1, y: size.height))
                path.move(to: CGPoint(x: size.width * g2, y: 0)); path.addLine(to: CGPoint(x: size.width * g2, y: size.height))
                path.move(to: CGPoint(x: 0, y: size.height * g1)); path.addLine(to: CGPoint(x: size.width, y: size.height * g1))
                path.move(to: CGPoint(x: 0, y: size.height * g2)); path.addLine(to: CGPoint(x: size.width, y: size.height * g2))
            case .crosshair:
                let cx = size.width / 2, cy = size.height / 2, arm: CGFloat = 20
                path.move(to: CGPoint(x: cx - arm, y: cy)); path.addLine(to: CGPoint(x: cx + arm, y: cy))
                path.move(to: CGPoint(x: cx, y: cy - arm)); path.addLine(to: CGPoint(x: cx, y: cy + arm))
            }
            context.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: 0.75)
        }
    }
}

private func aspectFitRect(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
    guard imageSize.width > 0, imageSize.height > 0, containerSize.width > 0, containerSize.height > 0 else {
        return CGRect(origin: .zero, size: containerSize)
    }
    let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
    let w = imageSize.width * scale
    let h = imageSize.height * scale
    return CGRect(x: (containerSize.width - w) / 2, y: (containerSize.height - h) / 2, width: w, height: h)
}

// MARK: - Gallery & Editor Sheet

enum GalleryRoute: Equatable {
    case grid
    case viewer(CapturedMediaItem)
    case editPhoto(CapturedMediaItem)
    case editVideo(CapturedMediaItem)
}

struct GallerySheet: View {
    @ObservedObject var vm: CameraViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var route: GalleryRoute = .grid
    @State private var filter: GalleryFilter = .all
    @State private var player: AVPlayer?
    @State private var pendingDeleteItem: CapturedMediaItem?

    private var filteredItems: [CapturedMediaItem] {
        switch filter {
        case .all: return vm.recentItems
        case .photos: return vm.recentItems.filter { !$0.isVideo }
        case .videos: return vm.recentItems.filter { $0.isVideo }
        }
    }

    var body: some View {
        Group {
            switch route {
            case .grid:
                galleryGridView
            case .viewer(let item):
                mediaViewer(item: item)
            case .editPhoto(let item):
                PhotoEditorView(
                    item: item,
                    defaultFormat: vm.photoFormat,
                    defaultQuality: vm.jpegQuality,
                    onCancel: { route = .viewer(item) },
                    onSaveNew: { url in
                        let updated = vm.refreshMediaLibrary()
                        if let found = updated.first(where: { $0.url == url }) {
                            route = .viewer(found)
                        } else {
                            route = .grid
                        }
                        vm.showStatus("Düzenlenen fotoğraf kaydedildi")
                    },
                    onOverwrite: {
                        vm.refreshMediaLibrary()
                        route = .viewer(item)
                        vm.showStatus("Fotoğraf güncellendi")
                    },
                    makeOutputURL: { ext in vm.editedOutputURL(for: item.url, ext: ext) }
                )
            case .editVideo(let item):
                VideoEditorView(
                    item: item,
                    onCancel: { route = .viewer(item) },
                    onSaveNew: { url in
                        let updated = vm.refreshMediaLibrary()
                        if let found = updated.first(where: { $0.url == url }) {
                            route = .viewer(found)
                        } else {
                            route = .grid
                        }
                        vm.showStatus("Düzenlenen video kaydedildi")
                    },
                    makeOutputURL: { vm.editedOutputURL(for: item.url, ext: "mov") }
                )
            }
        }
        .frame(width: 920, height: 620)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .alert("Silmek istediğine emin misin?", isPresented: Binding(
            get: { pendingDeleteItem != nil },
            set: { if !$0 { pendingDeleteItem = nil } }
        )) {
            Button("Vazgeç", role: .cancel) { pendingDeleteItem = nil }
            Button("Sil", role: .destructive) {
                if let item = pendingDeleteItem {
                    player?.pause()
                    player = nil
                    vm.deleteItem(item)
                    pendingDeleteItem = nil
                    route = .grid
                }
            }
        } message: {
            Text(pendingDeleteItem?.url.lastPathComponent ?? "")
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    private var galleryGridView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("Galeri")
                    .font(.system(size: 16, weight: .semibold))
                Text("\(filteredItems.count) öğe")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                Spacer()

                Picker("", selection: $filter) {
                    ForEach(GalleryFilter.allCases) { f in
                        Text(f.title).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)

                Spacer()

                Button("Klasörü Aç") { vm.openSaveFolder() }
                    .controlSize(.small)

                Button("Kapat") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color(white: 0.1))

            Divider().opacity(0.35)

            if filteredItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("Henüz çekim yok")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 10)], spacing: 10) {
                        ForEach(filteredItems) { item in
                            Button {
                                setupPlayer(for: item)
                                route = .viewer(item)
                            } label: {
                                GalleryGridTile(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private func mediaViewer(item: CapturedMediaItem) -> some View {
        let index = filteredItems.firstIndex(of: item)

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    player?.pause()
                    player = nil
                    route = .grid
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Galeri")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.iosYellow)
                }
                .buttonStyle(.plain)

                Spacer()

                VStack(spacing: 1) {
                    Text(item.url.lastPathComponent)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Text("\(item.formattedDate) • \(item.formattedSize)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Kapat") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color(white: 0.1))

            Divider().opacity(0.35)

            ZStack {
                Color.black

                if item.isVideo {
                    if let player {
                        NativeVideoPlayerView(player: player)
                    } else {
                        ProgressView()
                    }
                } else if let image = NSImage(contentsOf: item.url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(14)
                } else {
                    Text("Görsel yüklenemedi")
                        .foregroundStyle(.secondary)
                }

                if let index, filteredItems.count > 1 {
                    AdaptiveGlassContainer(spacing: 12) {
                        HStack {
                            if index > 0 {
                                Button {
                                    let prev = filteredItems[index - 1]
                                    setupPlayer(for: prev)
                                    route = .viewer(prev)
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 36, height: 36)
                                        .adaptiveGlass(
                                            shape: .circle,
                                            interactive: true,
                                            clear: true,
                                            fallbackFill: .black.opacity(0.55)
                                        )
                                }
                                .buttonStyle(.plain)
                                .padding(.leading, 14)
                            }
                            Spacer()
                            if index < filteredItems.count - 1 {
                                Button {
                                    let next = filteredItems[index + 1]
                                    setupPlayer(for: next)
                                    route = .viewer(next)
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 36, height: 36)
                                        .adaptiveGlass(
                                            shape: .circle,
                                            interactive: true,
                                            clear: true,
                                            fallbackFill: .black.opacity(0.55)
                                        )
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 14)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.35)

            HStack(spacing: 14) {
                Button {
                    player?.pause()
                    player = nil
                    if item.isVideo {
                        route = .editVideo(item)
                    } else {
                        route = .editPhoto(item)
                    }
                } label: {
                    Label("Düzenle", systemImage: "slider.horizontal.3")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .adaptiveProminentButtonStyle()
                .controlSize(.regular)

                Spacer()

                ShareButton(url: item.url)

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                } label: {
                    Label("Finder", systemImage: "folder")
                }
                .controlSize(.small)

                Button(role: .destructive) {
                    pendingDeleteItem = item
                } label: {
                    Label("Sil", systemImage: "trash")
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color(white: 0.1))
        }
        .onAppear {
            if item.isVideo && player == nil {
                setupPlayer(for: item)
            }
        }
    }

    private func setupPlayer(for item: CapturedMediaItem) {
        player?.pause()
        if item.isVideo {
            player = AVPlayer(url: item.url)
        } else {
            player = nil
        }
    }
}

struct GalleryGridTile: View {
    let item: CapturedMediaItem
    @State private var thumbnail: NSImage?
    @State private var durationText: String?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color(white: 0.14)

            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
            } else {
                Image(systemName: item.isVideo ? "video.fill" : "photo")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if item.isVideo {
                HStack(spacing: 4) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8))
                    if let durationText {
                        Text(durationText)
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .adaptiveGlass(shape: .capsule, clear: true, fallbackFill: .black.opacity(0.65))
                .padding(6)
            }
        }
        .aspectRatio(4.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
        .contentShape(Rectangle())
        .task(id: item.url) {
            if !item.isVideo {
                let url = item.url
                let cg = await Task.detached(priority: .utility) {
                    ImageThumbnailLoader.loadCGImage(from: url, maxPixelSize: 400)
                }.value
                if let cg {
                    thumbnail = NSImage(cgImage: cg, size: .zero)
                }
            } else {
                let asset = AVURLAsset(url: item.url)
                if let dur = try? await asset.load(.duration) {
                    let secs = max(0, Int(CMTimeGetSeconds(dur).rounded()))
                    durationText = String(format: "%02d:%02d", secs / 60, secs % 60)
                }
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 360, height: 270)
                if let result = try? await generator.image(at: .zero) {
                    thumbnail = NSImage(cgImage: result.image, size: .zero)
                }
            }
        }
    }
}

// MARK: - Photo Editor View

struct PhotoEditorView: View {
    let item: CapturedMediaItem
    let defaultFormat: PhotoFormat
    let defaultQuality: Double
    let onCancel: () -> Void
    let onSaveNew: (URL) -> Void
    let onOverwrite: () -> Void
    let makeOutputURL: (String) -> URL

    @State private var edit = PhotoEditSettings()
    @State private var sourceCI: CIImage?
    @State private var previewImage: NSImage?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var renderTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("İptal", action: onCancel)
                    .controlSize(.small)

                Spacer()

                Text("Fotoğraf Düzenle")
                    .font(.system(size: 14, weight: .semibold))

                Spacer()

                Button("Otomatik") {
                    edit.exposure = 0.22
                    edit.contrast = 1.12
                    edit.saturation = 1.14
                    edit.warmth = 0.08
                    edit.sharpness = 0.25
                }
                .controlSize(.small)

                Button("Sıfırla") {
                    edit = PhotoEditSettings()
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color(white: 0.1))

            Divider().opacity(0.35)

            HStack(spacing: 0) {
                ZStack {
                    Color.black
                    if let previewImage {
                        Image(nsImage: previewImage)
                            .resizable()
                            .scaledToFit()
                            .padding(18)
                    } else if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView("Yükleniyor…")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().opacity(0.35)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            editorSectionTitle("Kırp & Yön")
                            HStack(spacing: 8) {
                                Button {
                                    edit.rotationDegrees = (edit.rotationDegrees + 90) % 360
                                } label: {
                                    Label("Döndür", systemImage: "rotate.right")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    edit.mirrorHorizontal.toggle()
                                } label: {
                                    Label("Aynala", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(edit.mirrorHorizontal ? Color.iosYellow : nil)
                                .controlSize(.small)

                                Button {
                                    edit.flipVertical.toggle()
                                } label: {
                                    Label("Ters", systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(edit.flipVertical ? Color.iosYellow : nil)
                                .controlSize(.small)
                            }

                            Picker("", selection: $edit.aspectRatio) {
                                ForEach(AspectRatioOption.allCases) { r in
                                    Text(r.title).tag(r)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        Divider().opacity(0.3)

                        VStack(alignment: .leading, spacing: 8) {
                            editorSectionTitle("Filtre")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], spacing: 6) {
                                ForEach(CameraFilter.allCases) { f in
                                    let selected = edit.filter == f
                                    Button {
                                        edit.filter = f
                                    } label: {
                                        Text(f.title)
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .foregroundStyle(selected ? .black : .white)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(selected ? Color.iosYellow : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().opacity(0.3)

                        VStack(alignment: .leading, spacing: 10) {
                            editorSectionTitle("Işık & Renk")
                            editorSlider("Pozlama", value: $edit.exposure, range: -2.0...2.0, format: "%+.2f")
                            editorSlider("Kontrast", value: $edit.contrast, range: 0.5...1.8, format: "%.2f")
                            editorSlider("Doygunluk", value: $edit.saturation, range: 0.0...2.0, format: "%.2f")
                            editorSlider("Sıcaklık", value: $edit.warmth, range: -1.0...1.0, format: "%+.2f")
                            editorSlider("Vinyet", value: $edit.vignette, range: 0.0...1.0, format: "%.0f%%", multiplier: 100)
                            editorSlider("Keskinlik", value: $edit.sharpness, range: 0.0...1.0, format: "%.0f%%", multiplier: 100)
                        }
                    }
                    .padding(16)
                }
                .frame(width: 280)
                .background(Color(white: 0.11))
            }

            Divider().opacity(0.35)

            HStack {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.iosRed)
                }
                Spacer()
                if isSaving {
                    ProgressView().controlSize(.small)
                }
                Button("Üzerine Kaydet") {
                    save(overwrite: true)
                }
                .disabled(isSaving || sourceCI == nil)
                .controlSize(.regular)

                Button("Yeni Kopya Kaydet") {
                    save(overwrite: false)
                }
                .adaptiveProminentButtonStyle()
                .disabled(isSaving || sourceCI == nil)
                .controlSize(.regular)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color(white: 0.1))
        }
        .task {
            let url = item.url
            let loaded = await Task.detached(priority: .userInitiated) {
                CIImage(contentsOf: url, options: [.applyOrientationProperty: true]).map { SendableBox(value: $0) }
            }.value
            guard let loaded else {
                errorMessage = "Fotoğraf dosyası açılamadı."
                return
            }
            sourceCI = loaded.value
            schedulePreviewRender()
        }
        .onChange(of: edit) { _, _ in
            schedulePreviewRender()
        }
    }

    private func schedulePreviewRender() {
        guard let sourceCI else { return }
        let srcBox = SendableBox(value: sourceCI)
        let currentEdit = edit
        renderTask?.cancel()
        renderTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(for: .milliseconds(25))
            if Task.isCancelled { return }
            let cg = MediaEditor.renderPhotoPreview(from: srcBox.value, settings: currentEdit)
            if let cg, !Task.isCancelled {
                await MainActor.run {
                    previewImage = NSImage(cgImage: cg, size: .zero)
                }
            }
        }
    }

    private func save(overwrite: Bool) {
        isSaving = true
        errorMessage = nil
        let sourceURL = item.url
        let format: PhotoFormat
        if overwrite {
            switch sourceURL.pathExtension.lowercased() {
            case "heic": format = .heic
            case "png": format = .png
            default: format = .jpeg
            }
        } else {
            format = defaultFormat
        }
        let outputURL = overwrite ? sourceURL : makeOutputURL(format.fileExtension)
        let currentEdit = edit
        let quality = defaultQuality

        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try MediaEditor.saveEditedPhoto(sourceURL: sourceURL, outputURL: outputURL, settings: currentEdit, format: format, quality: quality)
                }.value
                isSaving = false
                if overwrite { onOverwrite() } else { onSaveNew(outputURL) }
            } catch {
                isSaving = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Video Editor View

struct VideoEditorView: View {
    let item: CapturedMediaItem
    let onCancel: () -> Void
    let onSaveNew: (URL) -> Void
    let makeOutputURL: () -> URL

    @State private var player: AVPlayer?
    @State private var duration: Double = 0
    @State private var edit = VideoEditSettings()
    @State private var stripFrames: [NSImage] = []
    @State private var isExporting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("İptal", action: onCancel)
                    .disabled(isExporting)
                    .controlSize(.small)

                Spacer()

                Text("Video Düzenle")
                    .font(.system(size: 14, weight: .semibold))

                Spacer()

                Button("Sıfırla") {
                    edit = VideoEditSettings(trimStart: 0, trimEnd: duration)
                }
                .disabled(isExporting)
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color(white: 0.1))

            Divider().opacity(0.35)

            HStack(spacing: 0) {
                VStack(spacing: 12) {
                    ZStack {
                        Color.black
                        if let player {
                            NativeVideoPlayerView(player: player)
                                .scaleEffect(x: edit.mirrorHorizontal ? -1 : 1, y: edit.flipVertical ? -1 : 1)
                                .rotationEffect(.degrees(Double(edit.rotationDegrees)))
                                .brightness(edit.exposure * 0.18)
                                .contrast(edit.contrast * edit.filter.previewContrastBonus)
                                .saturation(edit.filter.previewSaturation * edit.saturation)
                                .colorMultiply(edit.filter.previewTintColor)
                                .clipped()
                        } else if let errorMessage {
                            Text(errorMessage)
                                .foregroundStyle(.secondary)
                        } else {
                            ProgressView("Video yükleniyor…")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.horizontal, 14)
                    .padding(.top, 12)

                    VStack(spacing: 8) {
                        trimTimeline
                            .frame(height: 50)

                        HStack {
                            Text("Başlangıç: \(formatTime(edit.trimStart))")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)

                            Button("Şu Andan") {
                                if let player {
                                    let t = CMTimeGetSeconds(player.currentTime())
                                    edit.trimStart = min(max(0, t), max(0, edit.trimEnd - 0.25))
                                }
                            }
                            .controlSize(.mini)

                            Spacer()

                            Text("Seçili: \(formatTime(max(0, edit.trimEnd - edit.trimStart)))")
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.iosYellow)

                            Spacer()

                            Button("Şu Ana") {
                                if let player {
                                    let t = CMTimeGetSeconds(player.currentTime())
                                    edit.trimEnd = max(min(duration, t), min(duration, edit.trimStart + 0.25))
                                }
                            }
                            .controlSize(.mini)

                            Text("Bitiş: \(formatTime(edit.trimEnd))")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }

                Divider().opacity(0.35)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            editorSectionTitle("Ses & Yön")
                            Toggle("Sesi Kapat (Sessiz Video)", isOn: $edit.muteAudio)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .font(.system(size: 12))

                            HStack(spacing: 8) {
                                Button {
                                    edit.rotationDegrees = (edit.rotationDegrees + 90) % 360
                                } label: {
                                    Label("Döndür", systemImage: "rotate.right")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    edit.mirrorHorizontal.toggle()
                                } label: {
                                    Label("Aynala", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(edit.mirrorHorizontal ? Color.iosYellow : nil)
                                .controlSize(.small)

                                Button {
                                    edit.flipVertical.toggle()
                                } label: {
                                    Label("Ters", systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(edit.flipVertical ? Color.iosYellow : nil)
                                .controlSize(.small)
                            }
                        }

                        Divider().opacity(0.3)

                        VStack(alignment: .leading, spacing: 8) {
                            editorSectionTitle("Filtre")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], spacing: 6) {
                                ForEach(CameraFilter.allCases) { f in
                                    let selected = edit.filter == f
                                    Button {
                                        edit.filter = f
                                    } label: {
                                        Text(f.title)
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .foregroundStyle(selected ? .black : .white)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(selected ? Color.iosYellow : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().opacity(0.3)

                        VStack(alignment: .leading, spacing: 10) {
                            editorSectionTitle("Işık & Renk")
                            editorSlider("Pozlama", value: $edit.exposure, range: -1.5...1.5, format: "%+.2f")
                            editorSlider("Kontrast", value: $edit.contrast, range: 0.5...1.8, format: "%.2f")
                            editorSlider("Doygunluk", value: $edit.saturation, range: 0.0...2.0, format: "%.2f")
                            editorSlider("Sıcaklık", value: $edit.warmth, range: -1.0...1.0, format: "%+.2f")
                        }
                    }
                    .padding(16)
                }
                .frame(width: 276)
                .background(Color(white: 0.11))
            }

            Divider().opacity(0.35)

            HStack {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.iosRed)
                }
                Spacer()
                if isExporting {
                    ProgressView("Dışa aktarılıyor…")
                        .controlSize(.small)
                        .padding(.trailing, 8)
                }
                Button("Yeni Video Kaydet") {
                    exportEditedVideo()
                }
                .adaptiveProminentButtonStyle()
                .disabled(isExporting || duration <= 0.1)
                .controlSize(.regular)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color(white: 0.1))
        }
        .task {
            let asset = AVURLAsset(url: item.url)
            let p = AVPlayer(url: item.url)
            player = p
            if let dur = try? await asset.load(.duration) {
                let secs = max(0.2, CMTimeGetSeconds(dur))
                duration = secs
                edit.trimStart = 0
                edit.trimEnd = secs
                loadFilmstrip(for: asset, totalSeconds: secs)
            } else {
                errorMessage = "Video süresi okunamadı."
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    private var trimTimeline: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let safeDur = max(0.2, duration)
            let minGap = min(0.25, safeDur * 0.5)
            let startRatio = min(max(0, edit.trimStart / safeDur), 1)
            let endRatio = min(max(startRatio + 0.01, edit.trimEnd / safeDur), 1)
            let startX = startRatio * w
            let endX = endRatio * w

            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if stripFrames.isEmpty {
                        Color(white: 0.16)
                    } else {
                        ForEach(Array(stripFrames.enumerated()), id: \.offset) { _, frame in
                            Image(nsImage: frame)
                                .resizable()
                                .scaledToFill()
                                .frame(width: w / CGFloat(stripFrames.count), height: geo.size.height)
                                .clipped()
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                Rectangle()
                    .fill(.black.opacity(0.65))
                    .frame(width: startX, height: geo.size.height)
                Rectangle()
                    .fill(.black.opacity(0.65))
                    .frame(width: max(0, w - endX), height: geo.size.height)
                    .offset(x: endX)

                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.iosYellow, lineWidth: 3)
                    .frame(width: max(12, endX - startX), height: geo.size.height)
                    .offset(x: startX)

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.iosYellow)
                    .frame(width: 12, height: geo.size.height)
                    .overlay(
                        RoundedRectangle(cornerRadius: 1)
                            .fill(.black.opacity(0.65))
                            .frame(width: 2, height: 18)
                    )
                    .offset(x: startX)
                    .gesture(
                        DragGesture(coordinateSpace: .named("trimTimeline"))
                            .onChanged { value in
                                let ratio = min(max(0, value.location.x / w), 1)
                                let newStart = min(ratio * safeDur, edit.trimEnd - minGap)
                                edit.trimStart = max(0, newStart)
                                player?.seek(to: CMTime(seconds: edit.trimStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                            }
                    )

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.iosYellow)
                    .frame(width: 12, height: geo.size.height)
                    .overlay(
                        RoundedRectangle(cornerRadius: 1)
                            .fill(.black.opacity(0.65))
                            .frame(width: 2, height: 18)
                    )
                    .offset(x: max(0, endX - 12))
                    .gesture(
                        DragGesture(coordinateSpace: .named("trimTimeline"))
                            .onChanged { value in
                                let ratio = min(max(0, value.location.x / w), 1)
                                let newEnd = max(ratio * safeDur, edit.trimStart + minGap)
                                edit.trimEnd = min(safeDur, newEnd)
                                player?.seek(to: CMTime(seconds: edit.trimEnd, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                            }
                    )
            }
            .coordinateSpace(name: "trimTimeline")
        }
    }

    private func loadFilmstrip(for asset: AVURLAsset, totalSeconds: Double) {
        Task {
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 160, height: 90)
            let count = 8
            var images: [NSImage] = []
            for i in 0..<count {
                let t = totalSeconds * (Double(i) / Double(count))
                if let res = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)) {
                    images.append(NSImage(cgImage: res.image, size: .zero))
                }
            }
            stripFrames = images
        }
    }

    private func exportEditedVideo() {
        player?.pause()
        isExporting = true
        errorMessage = nil
        let sourceURL = item.url
        let outputURL = makeOutputURL()
        let currentEdit = edit

        Task {
            do {
                try await MediaEditor.exportVideo(sourceURL: sourceURL, outputURL: outputURL, settings: currentEdit)
                isExporting = false
                onSaveNew(outputURL)
            } catch {
                isExporting = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let mins = Int(clamped) / 60
        let secs = clamped - Double(mins * 60)
        return String(format: "%02d:%04.1f", mins, secs)
    }
}

// MARK: - Shared Editor UI Helpers

private func editorSectionTitle(_ title: String) -> some View {
    Text(title.uppercased())
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(.secondary)
        .tracking(0.6)
}

private func editorSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, format: String, multiplier: Double = 1.0) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(String(format: format, value.wrappedValue * multiplier))
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        Slider(value: value, in: range)
            .controlSize(.small)
            .tint(Color.iosYellow)
    }
}

// MARK: - Native Video Player (AVPlayerView)

struct NativeVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer
    var showsControls: Bool = true

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = showsControls ? .floating : .none
        view.showsFullScreenToggleButton = showsControls
        view.videoGravity = .resizeAspect
        view.allowsPictureInPicturePlayback = false
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
        let desiredStyle: AVPlayerViewControlsStyle = showsControls ? .floating : .none
        if nsView.controlsStyle != desiredStyle {
            nsView.controlsStyle = desiredStyle
        }
        nsView.showsFullScreenToggleButton = showsControls
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Void) {
        nsView.player?.pause()
        nsView.player = nil
    }
}

// MARK: - Share Button

struct ShareButton: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            title: "Paylaş",
            image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Paylaş") ?? NSImage(),
            target: context.coordinator,
            action: #selector(Coordinator.share(_:))
        )
        button.bezelStyle = .rounded
        button.imagePosition = .imageLeading
        button.controlSize = .small
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.url = url
        nsView.target = context.coordinator
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    @MainActor
    final class Coordinator: NSObject {
        var url: URL
        init(url: URL) { self.url = url }

        @objc func share(_ sender: NSButton) {
            let picker = NSSharingServicePicker(items: [url])
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}
