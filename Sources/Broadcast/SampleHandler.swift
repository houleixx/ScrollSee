import CoreImage
import ReplayKit
import os
import UniformTypeIdentifiers
import UserNotifications

final class SampleHandler: RPBroadcastSampleHandler {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var directory: URL?
    private var last = -Double.infinity
    private var count = 0
    private let deadline = CaptureDeadline()
    private var noticeID: String?
    private var completedFolder: URL?
    private var registration = OSAllocatedUnfairLock(initialState: false)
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
        registration = OSAllocatedUnfairLock(initialState: false)
        completedFolder = nil
        noticeID = nil
        last = -.infinity
        motion = CaptureMotion()
        guard let root = Inbox.root else { return fail(tr("请检查 ScrollSee 的 App Group 配置")) }
        let url = root.appendingPathComponent("\(Date().timeIntervalSince1970).pending")
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            var folder = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            directory = folder
            noticeID = folder.lastPathComponent
            report("started")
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
        let arrival = DispatchTime.now()
        let frame = CIImage(cvPixelBuffer: buffer)
        guard shouldWrite(frame, at: time) else { return }
        if count >= 300 {
            complete(automatic: false)
            return fail(tr("已达到单次采集上限，请返回 ScrollSee 查看"))
        }
        // Motion detection uses only a tiny gray sample; the saved frame must
        // retain every pixel ReplayKit supplies. PNG avoids JPEG ringing on text.
        let url = directory.appendingPathComponent(String(format: "%04d.png", count))
        do {
            try autoreleasepool {
                try context.writePNGRepresentation(
                    of: frame, to: url, format: .RGBA8,
                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    options: [:])
            }
            count += 1
            if motion.shouldRestartDeadline {
                // Give iOS the deadline while frames are still arriving. Each new
                // scroll replaces the previous request using the same identifier.
                let remaining = CaptureDeadline.remaining(since: arrival)
                deadline.restart(after: remaining) { [weak self] in self?.complete(automatic: true) }
                notify(after: max(0.1, remaining + 0.1))
            }
        } catch { fail(error.localizedDescription) }
    }

    override func broadcastPaused() {
        deadline.queue.sync {
            guard directory != nil, count > 0 else { return }
            // A system pause can arrive before motion confirmation. Preserve an
            // existing scroll deadline, otherwise start one from the pause.
            guard !motion.confirmed else { return }
            report("broadcast paused")
            deadline.restart { [weak self] in self?.complete(automatic: true) }
        }
    }

    override func broadcastResumed() {
        deadline.queue.sync {
            if !motion.confirmed { deadline.cancel() }
        }
    }

    override func broadcastFinished() {
        deadline.queue.sync {
            if let folder = completedFolder {
                // Screen sharing can end long after capture finished. Only remind
                // for an unopened session, replacing any previous notification.
                guard FileManager.default.fileExists(atPath: folder.path),
                    !Inbox.wasOpened(folder) else { return }
                report("retry after broadcast")
                notify(after: 1, finished: true)
                completedFolder = nil
            } else {
                complete(automatic: false)
            }
        }
    }

    private func checkDelivery() {
        #if DEBUG
        guard let noticeID else { return }
        let queue = deadline.queue
        queue.asyncAfter(deadline: .now() + 1) {
            UNUserNotificationCenter.current().getDeliveredNotifications { notices in
                let found = notices.contains { $0.request.identifier == noticeID }
                queue.async { SampleHandler.logEvent(found ? "in notification center" : "not in notification center") }
            }
        }
        #endif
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
            let ready = directory.deletingPathExtension().appendingPathExtension("ready")
            try FileManager.default.moveItem(at: directory, to: ready)
            report(automatic ? "completed automatically" : "completed manually")
            if automatic {
                completedFolder = ready
                if !registration.withLock({ $0 }) { notify(after: nil) }
                checkDelivery()
            } else {
                notify(after: 1, finished: true)
            }
        } catch { fail(error.localizedDescription) }
    }

    private func notify(after delay: TimeInterval?, finished: Bool = false) {
        guard let noticeID else { return }
        let message = UNMutableNotificationContent()
        message.title = finished ? tr("录屏已结束") : tr("滚动截图采集完成")
        message.interruptionLevel = .active
        message.body = finished
            ? tr("轻点查看并编辑长图。") : tr("请点顶部红色标记结束录屏，再返回 ScrollSee 查看长图。")
        let trigger = delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        // Reusing the ID of an already delivered notification can update it
        // silently. End-of-broadcast reminders are a separate delivery.
        let center = UNUserNotificationCenter.current()
        if finished {
            center.removePendingNotificationRequests(withIdentifiers: [noticeID])
            center.removeDeliveredNotifications(withIdentifiers: [noticeID])
        }
        message.userInfo = ["capture": noticeID]
        let id = finished ? noticeID + ".finished" : noticeID
        let request = UNNotificationRequest(identifier: id, content: message, trigger: trigger)
        // Completion may run on another queue or after the next request.
        // Associate acceptance with this request only.
        let accepted = OSAllocatedUnfairLock(initialState: false)
        registration = accepted
        let queue = deadline.queue
        // ReplayKit can terminate the extension as soon as broadcastFinished
        // returns. Wait only for registration, never for notification delivery.
        let receipt = finished ? DispatchSemaphore(value: 0) : nil
        center.add(request) { error in
            defer { receipt?.signal() }
            if let error {
                let code = (error as NSError).code
                Logger().error("Capture notification failed: \(code)")
                if !finished { queue.async { SampleHandler.logEvent("notification error \(code)") } }
            } else {
                accepted.withLock { $0 = true }
                if !finished {
                    queue.async { SampleHandler.logEvent(delay == nil ? "immediate accepted" : "timer accepted") }
                }
            }
        }
        if let receipt {
            if receipt.wait(timeout: .now() + 0.6) == .timedOut {
                report("post-broadcast registration timed out")
            } else {
                report(accepted.withLock { $0 } ? "post-broadcast accepted" : "post-broadcast failed")
                // Home can open the project while iOS registers the request.
                if let root = Inbox.root {
                    let ready = root.appendingPathComponent(noticeID).deletingPathExtension().appendingPathExtension("ready")
                    if Inbox.wasOpened(ready) || !FileManager.default.fileExists(atPath: ready.path) {
                        center.removePendingNotificationRequests(withIdentifiers: [id])
                    }
                }
            }
        }
    }

    private func report(_ event: String) {
        Self.logEvent("\(event), frames=\(count), scroll=\(motion.confirmed)")
    }

    // A bounded, local diagnostic for the last run. No frames, paths or app names.
    private static func logEvent(_ event: String) {
        #if DEBUG
        guard let root = Inbox.root else { return }
        let url = root.appendingPathComponent("capture-status.txt")
        let previous = event.hasPrefix("started") ? "" : (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let line = String(format: "%.2f ", ProcessInfo.processInfo.systemUptime) + event + "\n"
        try? (String(previous.suffix(900)) + line).write(to: url, atomically: true, encoding: .utf8)
        #endif
    }

    private func fail(_ reason: String) {
        if directory != nil, let noticeID {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [noticeID])
        }
        deadline.cancel()
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
        finishBroadcastWithError(
            NSError(domain: "ScrollSee", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]))
    }
}
