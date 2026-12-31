import AVFoundation
import CoreImage
import ImageIO

enum Source: Sendable {
    case photos([Data], direction: JoinDirection = .vertical)
    case recording(URL)
    case movie(URL)
    case webPage(Data)


    @concurrent func render(_ options: Cleanup) async throws -> (CGImage, Int) {
        let result = try await renderForReview(options)
        return (result.image, result.skipped)
    }

    @concurrent func renderForReview(_ options: Cleanup) async throws -> (
        image: CGImage, skipped: Int, reviewRows: [Int]
    ) {
        var stitch = Stitcher(options)
        var total = 0
        var dropped = 0
        var pending: Frame?
        func consumeVideo(_ frame: Frame) throws {
            try Task.checkCancellation()
            total += 1
            let before = stitch.skipped
            let count = stitch.matches
            try stitch.append(frame, minimumShift: frame.height / 7, bridge: pending)
            if before == stitch.skipped {
                pending = count == stitch.matches ? frame : nil
            }
            if stitch.skipped > before {
                // Skip the control centre and transitions at the start of a recording.
                if stitch.matches == 0 {
                    stitch = Stitcher(options, fixedDot: stitch.fixedDot)
                    pending = nil
                    try stitch.append(frame)
                    dropped += 1
                }
            }
        }
        func prepare(_ image: CGImage) throws -> Frame {
            var frame = try Frame(image)
            frame.fillStatusBarCorners()
            if options.homeIndicator { frame.removeHomeIndicator() }
            return frame
        }
        func decode(_ url: URL) throws -> Frame {
            // Capture frames are already in screen orientation. Decode the file
            // directly at full resolution, including older JPEG recordings.
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                let w = info[kCGImagePropertyPixelWidth] as? Int,
                let h = info[kCGImagePropertyPixelHeight] as? Int
            else { throw StitchError.unreadable }
            guard w > 0, h > 0, w <= 16000, h <= 16000, w <= 12_000_000 / h
            else { throw StitchError.size }
            let orientation = info[kCGImagePropertyOrientation] as? Int ?? 1
            let image = orientation == 1
                ? CGImageSourceCreateImageAtIndex(src, 0, nil)
                : CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(w, h),
                ] as CFDictionary)
            guard let image else { throw StitchError.unreadable }
            return try prepare(image)
        }
        switch self {
        case .webPage(let data):
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = info[kCGImagePropertyPixelWidth] as? Int,
                  let h = info[kCGImagePropertyPixelHeight] as? Int,
                  w > 0, h > 0, w <= 16000, h <= 16000, w <= 14_000_000 / h,
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw StitchError.unreadable }
            return (image, 0, [])
        case .photos(let data, let direction):
            let strip = try PhotoStrip(data, direction: direction, cleanup: options)
            return (try strip.image(), strip.unmatched, [])
        case .recording(let directory):
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.path < $1.path }
            for (index, url) in files.enumerated() {
                try autoreleasepool {
                    let frame = try decode(url)
                    if index == 0, options.dot, files.count >= 3 {
                        let count = min(9, files.count)
                        let samples = try (0..<count).compactMap { i -> Frame? in
                            try Task.checkCancellation()
                            let file = files[(files.count - 1) * i / (count - 1)]
                            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                                let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceThumbnailMaxPixelSize: 480,
                                ] as CFDictionary) else { return nil }
                            return try? Frame(image)
                        }
                        let dot = Frame.stationaryDot(in: samples, width: frame.width, height: frame.height)
                        stitch = Stitcher(options, fixedDot: dot)
                    }
                    try consumeVideo(frame)
                }
            }
        case .movie(let url):
            let asset = AVURLAsset(url: url)
            let length = try await asset.load(.duration).seconds
            guard length.isFinite, length > 0, length <= 60.1 else { throw StitchError.limit }
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw StitchError.unreadable
            }
            let transform = try await track.load(.preferredTransform)
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(
                track: track,
                outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ])
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { throw StitchError.unreadable }
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? StitchError.unreadable }
            defer { reader.cancelReading() }
            let context = CIContext(options: [.cacheIntermediates: false])
            var last = -Double.infinity
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard time - last >= 0.19, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                last = time
                try autoreleasepool {
                    let original = CIImage(cvPixelBuffer: buffer).transformed(by: transform)
                    let extent = original.extent.integral
                    guard extent.width > 0, extent.height > 0,
                        extent.width <= 16000, extent.height <= 16000,
                        extent.width * extent.height <= 12_000_000
                    else { throw StitchError.size }
                    guard let image = context.createCGImage(original, from: extent) else {
                        throw StitchError.unreadable
                    }
                    try consumeVideo(prepare(image))
                }
            }
            guard reader.status == .completed else { throw reader.error ?? StitchError.unreadable }
        }
        if let pending {
            // A tiny drift in the last frame alone does not establish a scrolling page.
            let minimum = stitch.matches == 0 ? max(3, pending.height / 100) : 2
            try stitch.append(pending, minimumShift: minimum, flushingPending: true)
        }
        guard total == 1 || stitch.matches > 0 else { throw StitchError.overlap }
        return (try stitch.image(), stitch.skipped + dropped, stitch.reviewRows)
    }
}
