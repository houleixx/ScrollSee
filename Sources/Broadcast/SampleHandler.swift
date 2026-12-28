import CoreImage
import ReplayKit
import OSLog
import UniformTypeIdentifiers
import UserNotifications

final class SampleHandler: RPBroadcastSampleHandler {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var directory: URL?
    private var last = -Double.infinity
    private var count = 0
    private let deadline = CaptureDeadline()
    private var motion = CaptureMotion()
    private let gray = CGColorSpaceCreateDeviceGray()

    private func shouldWrite(_ frame: CIImage, at time: Double) -> Bool {
        let w = CaptureMotion.width
        let h = CaptureMotion.height
        let scaled = frame.transformed(by: CGAffineTransform(
            scaleX: CGFloat(w) / frame.extent.width, y: CGFloat(h) / frame.extent.height))
        var sample = [UInt8](repeating: 0, count: w * h)
        sample.withUnsafeMutableBytes { bytes in
            context.render(scaled, toBitmap: bytes.baseAddress!, rowBytes: w,
                bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .L8, colorSpace: gray)
        }
        return motion.shouldWrite(sample, at: time)
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        deadline.queue.sync { start() }
    }

    private func start() {
        deadline.cancel()
        count = 0
        last = -.infinity
        motion = CaptureMotion()
        guard let root = Inbox.root else { return fail("请检查 ScrollSee 的 App Group 配置") }
        let url = root.appendingPathComponent("\(Date().timeIntervalSince1970).pending")
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            var folder = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            directory = folder
        } catch { fail(error.localizedDescription) }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .video else { return }
        deadline.queue.sync { process(sampleBuffer) }
    }

    private func process(_ sampleBuffer: CMSampleBuffer) {
        guard let directory, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time.isFinite, time < last || time - last >= 0.19 else { return }
        last = time
        let frame = CIImage(cvPixelBuffer: buffer)
        guard shouldWrite(frame, at: time) else { return }
        if count >= 300 {
            complete(automatic: false)
            return fail("已达到单次采集上限，请返回 ScrollSee 查看")
        }
        let scale = min(1, 900 / frame.extent.width)
        let url = directory.appendingPathComponent(String(format: "%04d.jpg", count))
        do {
            try context.writeJPEGRepresentation(
                of: frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
                to: url, colorSpace: CGColorSpaceCreateDeviceRGB(), options: [:])
            count += 1
            if motion.shouldRestartDeadline {
                deadline.restart { [weak self] in self?.complete(automatic: true) }
            }
        } catch { fail(error.localizedDescription) }
    }

    override func broadcastFinished() {
        deadline.queue.sync { complete(automatic: false) }
    }

    private func complete(automatic: Bool) {
        deadline.cancel()
        guard let directory else { return }
        self.directory = nil
        if count == 0 {
            try? FileManager.default.removeItem(at: directory)
            return
        }
        do {
            try FileManager.default.moveItem(
                at: directory, to: directory.deletingPathExtension().appendingPathExtension("ready"))
            let message = UNMutableNotificationContent()
            message.title = automatic ? "已停止采集" : "滚动截图已采集"
            message.body = automatic ? "轻点查看长图。系统录屏仍在运行，请点红色标记结束。" : "轻点以拼接和编辑长图"
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(
                    identifier: directory.lastPathComponent,
                    content: message, trigger: nil)
            ) { error in
                if let error {
                    Logger().error("Capture notification failed: \((error as NSError).code)")
                } else {
                    Logger().debug("Capture notification submitted")
                }
            }
        } catch { fail(error.localizedDescription) }
    }

    private func fail(_ reason: String) {
        deadline.cancel()
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
        finishBroadcastWithError(
            NSError(domain: "ScrollSee", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]))
    }
}
