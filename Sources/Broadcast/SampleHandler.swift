import CoreImage
import ReplayKit
import UniformTypeIdentifiers
import UserNotifications

final class SampleHandler: RPBroadcastSampleHandler {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var directory: URL?
    private var last = -Double.infinity
    private var count = 0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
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
        guard type == .video, let directory, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time - last >= 0.19 else { return }
        last = time
        if count >= 300 {
            broadcastFinished()
            return fail("已达到单次采集上限，请返回 ScrollSee 查看")
        }
        let frame = CIImage(cvPixelBuffer: buffer)
        let scale = min(1, 900 / frame.extent.width)
        let url = directory.appendingPathComponent(String(format: "%04d.jpg", count))
        do {
            try context.writeJPEGRepresentation(
                of: frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
                to: url, colorSpace: CGColorSpaceCreateDeviceRGB(), options: [:])
            count += 1
        } catch { fail(error.localizedDescription) }
    }

    override func broadcastFinished() {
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
            message.title = "滚动截图已采集"
            message.body = "轻点以拼接和编辑长图"
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(
                    identifier: directory.lastPathComponent,
                    content: message, trigger: nil), withCompletionHandler: nil)
        } catch { fail(error.localizedDescription) }
    }

    private func fail(_ reason: String) {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
        finishBroadcastWithError(
            NSError(domain: "ScrollSee", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]))
    }
}
