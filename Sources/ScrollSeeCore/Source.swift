import AVFoundation
import CoreImage
import ImageIO

enum Source: Sendable {
    case photos([Data], direction: JoinDirection = .vertical)
    case recording(URL)
    case movie(URL)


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
            try stitch.append(frame, minimumShift: frame.height / 7)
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
        func decode(_ data: Data) throws -> Frame {
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(
                    src, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 2000,
                    ] as CFDictionary)
            else { throw StitchError.unreadable }
            return try prepare(image)
        }
        switch self {
        case .photos(let data, let direction):
            let strip = try PhotoStrip(data, direction: direction, cleanup: options)
            return (try strip.image(), strip.unmatched, [])
        case .recording(let directory):
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "jpg" }.sorted { $0.path < $1.path }
            for (index, url) in files.enumerated() {
                try autoreleasepool {
                    let frame = try decode(Data(contentsOf: url))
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
                    let scale = min(1, 900 / original.extent.width, 2000 / original.extent.height)
                    let scaled = original.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                    guard let image = context.createCGImage(scaled, from: scaled.extent) else {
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
