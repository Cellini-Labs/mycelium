// Picture.swift: takes a picture of one window, reads the words in it, and makes it small.

import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import Vision

/// Takes a picture of one window only. Other windows, including those of blocked apps, are never in it,
/// even when they are on top.
func takePicture(pid: pid_t, title: String?, frame: CGRect?) async throws -> CGImage? {
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    let windows = content.windows.filter { $0.owningApplication?.processID == pid && $0.windowLayer == 0 }
    var fits = windows
    if let frame {
        // It must be the same window we read, so it has to be in the same place.
        fits = windows.filter {
            abs($0.frame.minX - frame.minX) < 3 && abs($0.frame.minY - frame.minY) < 3
                && abs($0.frame.width - frame.width) < 3 && abs($0.frame.height - frame.height) < 3
        }
    }
    // Two windows can lie exactly on top of each other, and one may be private. Tell them apart by title.
    if fits.count > 1, let title {
        fits = fits.filter { !($0.title ?? "").isEmpty && title.hasPrefix($0.title!) }
    }
    // Still not sure? Take no picture instead of guessing.
    guard fits.count == 1 else { return nil }
    let window = fits[0]

    let filter = SCContentFilter(desktopIndependentWindow: window)
    let settings = SCStreamConfiguration()
    settings.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
    settings.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
    settings.showsCursor = false
    settings.ignoreShadowsSingleWindow = true
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
}

/// One line of words in a picture. The box is in parts of the picture, and 0 is at the bottom.
struct PictureLine: Sendable {
    var text: String, box: CGRect
}

/// Reads the words in a picture with Apple Vision. This happens on the Mac.
func readPicture(_ image: CGImage) throws -> [String] { try readLines(image).map(\.text) }

func readLines(_ image: CGImage) throws -> [PictureLine] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["th-TH", "en-US"]
    request.usesLanguageCorrection = false  // correction can change names and codes
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { line in
        line.topCandidates(1).first.map { PictureLine(text: $0.string, box: line.boundingBox) }
    }
}

func readPicture(_ data: Data) -> [String] {
    openPicture(data).flatMap { try? readPicture($0) } ?? []
}

func openPicture(_ data: Data) -> CGImage? {
    CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
}

/// A 64 x 64 grey copy, only used to notice changes.
func tinyCopy(_ image: CGImage) -> [UInt8] {
    let side = 64
    var dots = [UInt8](repeating: 0, count: side * side)
    dots.withUnsafeMutableBytes { memory in
        let context = CGContext(
            data: memory.baseAddress, width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.interpolationQuality = .medium
        context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return dots
}

/// Shrinks and compresses the picture in memory. Nothing is written to disk here.
func compress(_ image: CGImage, as type: UTType = .heic, quality: Double = 0.5) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
    else { return nil }
    let options: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: quality,
        kCGImageDestinationImageMaxPixelSize: 1600,
    ]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
}
