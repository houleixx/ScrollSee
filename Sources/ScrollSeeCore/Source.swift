import AVFoundation
import CoreImage
import ImageIO

enum Source: Sendable {
    case photos([Data])
    case recording(URL)
    case movie(URL)

    func discard() {
        switch self {
        case .photos: break
        case .movie(let url), .recording(let url): try? FileManager.default.removeItem(at: url)
        }
    }

    // Read oriented dimensions without keeping all the decoded images in memory.
    private func photoWidth(_ data: Data) throws -> Int {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let w = properties[kCGImagePropertyPixelWidth] as? Int,
            let h = properties[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
        else { throw StitchError.unreadable }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let width = (5...8).contains(orientation) ? h : w
        return Int((Double(width) * min(1, 2000 / Double(max(w, h)))).rounded())
    }

    @concurrent func render(_ options: Cleanup) async throws -> (CGImage, Int) {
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
                    stitch = Stitcher(options)
                    pending = nil
                    try stitch.append(frame)
                    dropped += 1
                }
            }
        }
        func prepare(_ image: CGImage, width: Int? = nil) throws -> Frame {
            var frame = try Frame(image, targetWidth: width)
            if options.homeIndicator { frame.removeHomeIndicator() }
            return frame
        }
        func decode(_ data: Data, width: Int? = nil) throws -> Frame {
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(
                    src, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 2000,
                    ] as CFDictionary)
            else { throw StitchError.unreadable }
            return try prepare(image, width: width)
        }
        switch self {
        case .photos(let images):
            guard let width = try images.map(photoWidth).min() else { throw StitchError.unreadable }
            func join(at width: Int) throws -> (CGImage, Int) {
                var photos = Stitcher(options)
                for data in images {
                    try Task.checkCancellation()
                    try autoreleasepool { try photos.appendPhoto(decode(data, width: width)) }
                }
                return (try photos.image(), photos.skipped)
            }
            do {
                return try join(at: width)
            } catch StitchError.limit {
                // Preserve every selected photo when a long stack exceeds the canvas budget.
                let rows = images.count * 2000
                let scale = min(15980 / Double(rows), sqrt(13_980_000 / Double(rows * width)))
                let smaller = Int(Double(width) * scale)
                guard smaller >= 64, smaller < width else { throw StitchError.limit }
                return try join(at: smaller)
            }
        case .recording(let directory):
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "jpg" }.sorted { $0.path < $1.path }
            for url in files {
                try autoreleasepool { try consumeVideo(decode(Data(contentsOf: url))) }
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
        if let pending { try stitch.append(pending) }
        guard total == 1 || stitch.matches > 0 else { throw StitchError.overlap }
        return (try stitch.image(), stitch.skipped + dropped)
    }
}
