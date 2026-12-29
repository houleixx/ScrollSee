#if os(macOS)
    import Foundation
    import Testing
    import CoreGraphics
    import CoreText
    import CoreImage
    import ImageIO
    import UniformTypeIdentifiers
    @testable import ScrollSeeCore

    private func screenshot(_ offset: Int) throws -> CGImage {
        let ctx = try #require(
            CGContext(
                data: nil, width: 390, height: 844, bitsPerComponent: 8, bytesPerRow: 1560,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        func box(_ rect: CGRect, _ gray: CGFloat) {
            ctx.setFillColor(gray: gray, alpha: 1)
            ctx.fill(rect)
        }
        func label(_ text: String, y: Int) {
            let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, 17, nil)
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: text,
                    attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): font
                    ]))
            ctx.textPosition = CGPoint(x: 22, y: y)
            CTLineDraw(line, ctx)
        }
        box(CGRect(x: 0, y: 0, width: 390, height: 844), 1)
        for i in 0..<40 {
            let y = 710 - i * 53 + offset
            label(
                [
                    "长截图测试，逐行校准。", "请检查悬浮按钮遮挡处的文字", "午后去公园散步", "周六 9:30 在车站见。", "一起把照片整理成册吧！", "天气晴朗，适合远足。",
                    "这一段包含数字 0123456789",
                ][i % 7] + "  第 \(i) 行", y: y)
        }
        box(CGRect(x: 0, y: 770, width: 390, height: 74), 0.94)
        box(CGRect(x: 0, y: 0, width: 390, height: 70), 0.94)
        label("ScrollSee 测试", y: 795)
        box(CGRect(x: 385, y: 610 - offset / 4, width: 3, height: 130), 0.5)
        ctx.setFillColor(gray: 0.2, alpha: 1)
        ctx.fillEllipse(in: CGRect(x: 4, y: 380, width: 60, height: 60))
        ctx.setFillColor(gray: 0.95, alpha: 1)
        ctx.fillEllipse(in: CGRect(x: 17, y: 393, width: 34, height: 34))
        return try #require(ctx.makeImage())
    }

    @Test func detectScrollInTextPages() throws {
        let context = CIContext()
        let w = CaptureMotion.width, h = CaptureMotion.height
        var motion = CaptureMotion()
        for (index, offset) in [0, 8, 48, 155, 155].enumerated() {
            let image = CIImage(cgImage: try screenshot(offset))
            let scaled = image.transformed(by: CGAffineTransform(
                scaleX: CGFloat(w) / image.extent.width, y: CGFloat(h) / image.extent.height))
            var sample = [UInt8](repeating: 0, count: w * h)
            sample.withUnsafeMutableBytes {
                context.render(scaled, toBitmap: $0.baseAddress!, rowBytes: w,
                    bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .L8,
                    colorSpace: CGColorSpaceCreateDeviceGray())
            }
            _ = motion.shouldWrite(sample, at: Double(index) / 5)
            #expect(motion.scrolled == (1...3).contains(index), "offset \(offset)")
            #expect(motion.shouldRestartDeadline == (2...3).contains(index), "offset \(offset)")
        }
    }

    @Test func rejectDriftButKeepShortScroll() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (index, offset) in [0, 2, 2].enumerated() {
            try encoded(screenshot(offset)).write(to: folder.appendingPathComponent("\(index).jpg"))
        }
        await #expect(throws: StitchError.overlap) {
            _ = try await Source.recording(folder).render(Cleanup())
        }
        try encoded(screenshot(58)).write(to: folder.appendingPathComponent("3.jpg"))
        let (image, _) = try await Source.recording(folder).render(Cleanup())
        #expect(image.height == 902)
    }

    @Test func recordingPipeline() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for i in 0...20 {
            let url = folder.appendingPathComponent(String(format: "%04d.jpg", i))
            let dest = try #require(
                CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(dest, try screenshot(i * 40), nil)
            #expect(CGImageDestinationFinalize(dest))
        }
        // Optional synthetic ReplayKit inbox for a simulator smoke test.
        if let path = ProcessInfo.processInfo.environment["SCROLLSEE_SAMPLE_DIR"] {
            try FileManager.default.copyItem(at: folder, to: URL(fileURLWithPath: path))
        }
        let (result, skips) = try await Source.recording(folder).render(Cleanup())
        #expect(skips == 0)
        #expect(abs(result.height - 1644) <= 2)
        let frame = try Frame(result)
        #expect(frame.gray(9, 434) > 200)
        guard let ffmpeg = ProcessInfo.processInfo.environment["SCROLLSEE_FFMPEG"] else { return }
        let movie = folder.appendingPathComponent("test.mov")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.currentDirectoryURL = folder
        process.arguments = [
            "-loglevel", "error", "-framerate", "5", "-i", "%04d.jpg", "-pix_fmt", "yuv420p", "-c:v", "libx264",
            movie.path,
        ]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        let decoded = folder.appendingPathComponent("decoded")
        try FileManager.default.createDirectory(at: decoded, withIntermediateDirectories: false)
        let decoder = Process()
        decoder.executableURL = URL(fileURLWithPath: ffmpeg)
        decoder.currentDirectoryURL = decoded
        decoder.arguments = ["-loglevel", "error", "-i", movie.path, "-q:v", "2", "%04d.jpg"]
        try decoder.run()
        decoder.waitUntilExit()
        try #require(decoder.terminationStatus == 0)
        let (compressed, dropped) = try await Source.recording(decoded).render(Cleanup())
        #expect(abs(compressed.height - 1644) <= 3)
        #expect(dropped == 0)
        guard ProcessInfo.processInfo.environment["SCROLLSEE_AV_TEST"] == "1" else { return }
        let (video, misses) = try await Source.movie(movie).render(Cleanup())
        #expect(abs(video.height - 1644) <= 3)
        #expect(misses == 0)
    }

    private func encoded(_ image: CGImage, scale: Int = 1) throws -> Data {
        let ctx = try #require(
            CGContext(
                data: nil, width: image.width * scale, height: image.height * scale, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        let data = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try #require(ctx.makeImage()), nil)
        try #require(CGImageDestinationFinalize(dest))
        return data as Data
    }

    @Test func nativeResolutionRecording() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let data = try encoded(screenshot(0), scale: 3)
        try data.write(to: folder.appendingPathComponent("0000.png"))
        let (single, _) = try await Source.recording(folder).render(Cleanup(bar: false, dot: false))
        #expect(single.width == 1170)
        #expect(single.height == 2532)

        // Pixels outside the cleaned status bar must survive decoding and stitching.
        let src = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        let original = try Frame(decoded)
        let result = try Frame(single)
        let rows = (300 * original.width)..<(600 * original.width)
        #expect(result.pixels[rows].elementsEqual(original.pixels[rows]))

        try encoded(screenshot(210), scale: 3)
            .write(to: folder.appendingPathComponent("0001.png"))
        let (joined, skipped) = try await Source.recording(folder).render(Cleanup())
        #expect(joined.width == 1170)
        #expect(abs(joined.height - 3162) <= 3)
        #expect(skipped == 0)
    }

    @Test func nativeResolutionPhotos() async throws {
        let photos = try [0, 210].map { try encoded(screenshot($0), scale: 3) }
        let (joined, skipped) = try await Source.photos(photos).render(Cleanup())
        #expect(joined.width == 1170)
        #expect(abs(joined.height - 3162) <= 3)
        #expect(skipped == 0)
    }

    @Test(arguments: [0, 1, 80])
    func croppedScreens(trim: Int) async throws {
        let first = try encoded(screenshot(0))
        let second = try #require(screenshot(210).cropping(to: CGRect(x: 0, y: 0, width: 390, height: 844 - trim)))
        let (result, _) = try await Source.photos([first, try encoded(second)]).render(Cleanup())
        #expect(result.height == 1054 - trim)
    }

    @Test func mixedResolution() async throws {
        let input = try [encoded(screenshot(0)), encoded(screenshot(210), scale: 2)]
        let (result, _) = try await Source.photos(input).render(Cleanup())
        #expect(result.width == 390)
        #expect(result.height == 1054)
    }

    @Test func landscapePhoto() async throws {
        let landscape = try #require(screenshot(0).cropping(to: CGRect(x: 0, y: 0, width: 390, height: 200)))
        let (image, _) = try await Source.photos([try encoded(landscape)]).render(Cleanup())
        #expect(image.height == 200)
    }
    @Test func directStackPreservesMixedPhotos() async throws {
        let first = try #require(screenshot(0).cropping(to: CGRect(x: 0, y: 0, width: 390, height: 200)))
        let input = try [encoded(first), encoded(screenshot(720), scale: 2)]
        let source = Source.photos(input)
        let (result, direct) = try await source.render(Cleanup())
        #expect(direct == 1)
        #expect(result.width == 390)
        #expect(result.height == 1044)
    }

    @Test func shorterFirstImage() async throws {
        let first = try #require(screenshot(0).cropping(to: CGRect(x: 0, y: 0, width: 390, height: 780)))
        let input = try [encoded(first), encoded(screenshot(180)), encoded(screenshot(390))]
        let (result, _) = try await Source.photos(input).render(Cleanup())
        #expect(result.height == 1234)
    }

    @Test(arguments: [0, 1, 210])
    func orderedPhotos(shift: Int) async throws {
        let first = try encoded(screenshot(0))
        let second = shift == 0 ? first : try encoded(screenshot(shift))
        let (result, direct) = try await Source.photos([first, second]).render(Cleanup())
        #expect(result.height == 844 + shift)
        #expect(direct == 0)
    }
    @Test func duplicateBetweenOverlaps() async throws {
        let input = try [0, 210, 210, 410].map { try encoded(screenshot($0)) }
        let (result, direct) = try await Source.photos(input).render(Cleanup())
        #expect(result.height == 844 + 410)
        #expect(direct == 0)
    }
    @Test func fullSelectionOfDuplicates() async throws {
        let photo = try encoded(screenshot(0), scale: 2)
        let (result, direct) = try await Source.photos(Array(repeating: photo, count: 12)).render(Cleanup())
        #expect(result.height == 1688)
        #expect(direct == 0)
    }
    @Test(arguments: [false, true], [false, true])
    func homeIndicatorCleanup(dark: Bool, enabled: Bool) async throws {
        let ctx = try #require(
            CGContext(
                data: nil, width: 390, height: 844, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let background: CGFloat = dark ? 0 : 1
        ctx.setFillColor(gray: background, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 390, height: 844))
        ctx.setFillColor(gray: 1 - background, alpha: 1)
        let bar = CGRect(x: 128, y: 8, width: 134, height: 5)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        ctx.fillPath()
        let original = try #require(ctx.makeImage())
        let retina = try encoded(original, scale: 3)
        let (scaled, _) = try await Source.photos([retina]).render(Cleanup(homeIndicator: enabled))
        let resized = try Frame(scaled)
        #expect(resized.gray(resized.width / 2, resized.height - 25) == (dark == enabled ? 0 : 255))
        let data = try encoded(original)
        let (out, _) = try await Source.photos([data, data]).render(Cleanup(homeIndicator: enabled))
        let frame = try Frame(out)
        #expect(frame.gray(195, 833) == (dark == enabled ? 0 : 255))
        #expect(out.height == 844)
    }

    @Test func defaultCaptureEdges() async throws {
        let ctx = try #require(
            CGContext(
                data: nil, width: 390, height: 844, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let bounds = CGRect(x: 0, y: 0, width: 390, height: 844)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(bounds)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.addPath(CGPath(roundedRect: bounds, cornerWidth: 42, cornerHeight: 42, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 128, y: 8, width: 134, height: 5))
        let data = try encoded(#require(ctx.makeImage()))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("0000.jpg")
        let jpeg = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(jpeg, try #require(ctx.makeImage()), nil)
        try #require(CGImageDestinationFinalize(jpeg))
        for source in [Source.photos([data]), .recording(folder)] {
            let (image, _) = try await source.render(Cleanup())
            let frame = try Frame(image)
            #expect(frame.width == 390 && frame.height == 844)
            #expect(frame.gray(195, 833) < 10)
            let threshold = if case .recording = source { 235 } else { 248 }
            #expect((0..<44).allSatisfy { y in
                (0..<44).allSatisfy { x in frame.gray(x, y) > threshold && frame.gray(389 - x, y) > threshold }
            })
        }

        // Square edges, a single corner decoration and paired boxes are content.
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(bounds)
        ctx.setFillColor(gray: 0, alpha: 1)
        for x in [180, 0, 350] {
            ctx.fill(CGRect(x: x, y: 804, width: 40, height: 40))
            var frame = try Frame(#require(ctx.makeImage()))
            let original = frame.pixels
            frame.squareTopCorners()
            #expect(frame.pixels == original)
        }
    }

    @Test func horizontalOrderAndManualEdges() throws {
        let a = try encoded(screenshot(0))
        let b = try encoded(screenshot(310), scale: 2)
        let strip = try PhotoStrip([a, b, a], direction: .horizontal, cleanup: Cleanup())
        let original = try strip.image()
        #expect(original.width == 1170)
        #expect(original.height == 844)
        let result = try Frame(strip.image([0..<300, 20..<360, 10..<390]))
        #expect(result.width == 1020)
        let second = try Frame(strip.images[1])
        for y in 0..<844 {
            #expect(result.gray(312, y) == second.gray(32, y))
        }
        #expect(throws: StitchError.size) { try strip.image([0..<400, 0..<100, 0..<390]) }
    }

    @Test func verticalManualEdges() throws {
        let data = try [0, 210, 430].map { try encoded(screenshot($0)) }
        let strip = try PhotoStrip(data, direction: .vertical, cleanup: Cleanup())
        #expect(try strip.image().height == 1274)
        var cuts = strip.automatic
        cuts[0] = 0..<430
        cuts[1] = 210..<cuts[1].upperBound
        let result = try Frame(strip.image(cuts))
        #expect(result.height == 1284)
        let next = try Frame(strip.images[1])
        #expect(result.pixels[430*390..<431*390].elementsEqual(next.pixels[210*390..<211*390]))
        #expect(throws: StitchError.size) { try strip.image([]) }
    }

    @Test func protectsFooterContent() throws {
        for rect in [
            CGRect(x: 0, y: 8, width: 390, height: 1), CGRect(x: 128, y: 8, width: 134, height: 5),
            CGRect(x: 128, y: 8, width: 134, height: 16),
        ] {
            let ctx = try #require(
                CGContext(
                    data: nil, width: 390, height: 844, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            ctx.draw(try screenshot(0), in: CGRect(x: 0, y: 0, width: 390, height: 844))
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(rect)
            var frame = try Frame(try #require(ctx.makeImage()))
            let original = frame.pixels
            frame.removeHomeIndicator()
            #expect(frame.pixels == original)
        }
    }

    @Test(arguments: [JoinDirection.vertical, .horizontal])
    func reopenRecentBaseImage(direction: JoinDirection) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let frames = try [0, 300].map { offset in
            let data = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, try screenshot(offset), nil)
            try #require(CGImageDestinationFinalize(destination))
            return data as Data
        }
        var item = try await Recent.store(.photos(frames, direction: direction), in: root)
        let first = try await item.renderBase(cleanup: Cleanup(), cuts: nil)
        #expect(first.strip?.images.count == 2)
        item.state.edits.top = 0.1
        try item.write()
        let reopened = try Recent.read(item.id)
        let same = try await reopened.renderBase(cleanup: Cleanup(), cuts: nil)
        #expect(same.image === first.image)
        let cuts = [0..<100, 0..<150]
        let adjusted = try await reopened.renderBase(cleanup: Cleanup(), cuts: cuts)
        #expect((direction == .vertical ? adjusted.image.height : adjusted.image.width) == 250)
        item.state.edits.cuts = cuts
        try item.write()
        let edited = try Recent.read(item.id)
        let warm = try await edited.renderBase(cleanup: Cleanup(), cuts: edited.state.edits.cuts)
        #expect(warm.image === adjusted.image)
        let strip = try #require(warm.strip)
        let nextCuts = [0..<110, 20..<160]
        let next = try await strip.compose(nextCuts)
        item.state.edits.cuts = nextCuts
        try item.write()
        let rebuilt = try await Recent.read(item.id).renderBase(cleanup: Cleanup(), cuts: nextCuts)
        #expect(rebuilt.image !== adjusted.image)
        let expected = try Frame(next)
        let actual = try Frame(rebuilt.image)
        #expect(actual.pixels == expected.pixels)
        // Simulate a new process. With the input missing only a disk hit can succeed.
        let input = item.id.appending(path: "image-0")
        try FileManager.default.removeItem(at: input)
        item.evictMemory()
        let cold = try await Recent.read(item.id).renderBase(cleanup: Cleanup(), cuts: nextCuts)
        #expect(try Frame(cold.image).pixels == expected.pixels)
        let restoredStrip = try #require(cold.strip)
        #expect(restoredStrip.automatic == strip.automatic)
        #expect(try Frame(restoredStrip.image(cuts)).pixels == Frame(adjusted.image).pixels)
        #expect(await item.diskBase(cleanup: Cleanup(), cuts: cuts) == nil)
        #expect(await item.diskBase(cleanup: Cleanup(bar: false), cuts: nextCuts) == nil)
        try frames[0].write(to: input)
        try Data([0]).write(to: item.diskFolder.appending(path: "0.png"))
        item.evictMemory()
        let repaired = try await item.renderBase(cleanup: Cleanup(), cuts: nextCuts)
        #expect(try Frame(repaired.image).pixels == expected.pixels)
        let changed = try await reopened.renderBase(cleanup: Cleanup(bar: false), cuts: nextCuts)
        #expect(changed.image !== rebuilt.image)
        try item.delete()
        #expect(await item.diskBase(cleanup: Cleanup(bar: false), cuts: nextCuts) == nil)
        #expect(!FileManager.default.fileExists(atPath: item.diskFolder.path))
        #expect(item.cachedBase(cleanup: Cleanup(bar: false), cuts: nextCuts) == nil)
    }
#endif
