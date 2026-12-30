import ReplayKit
import SwiftUI

struct CapturePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> PickerHost { PickerHost() }
    func updateUIView(_ uiView: PickerHost, context: Context) {}

    final class PickerHost: UIView {
        private let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))

        init() {
            super.init(frame: .zero)
            clipsToBounds = true
            picker.preferredExtension = Bundle.main.bundleIdentifier.map { $0 + ".Broadcast" }
            picker.showsMicrophoneButton = false
            addSubview(picker)
            isAccessibilityElement = true
            accessibilityLabel = tr("开始滚动截图")
            accessibilityHint = tr("打开系统录屏面板，选择开始直播")
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard !bounds.isEmpty else { return }
            // The picker has non-interactive outer padding. Map its centre onto the
            // exact bounds of the button, leaving ReplayKit to handle the touch.
            picker.center = CGPoint(x: bounds.midX, y: bounds.midY)
            picker.transform = CGAffineTransform(scaleX: bounds.width / 28, y: bounds.height / 28)
        }

        override func accessibilityActivate() -> Bool {
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            guard let target = hitTest(center, with: nil), target !== self else { return false }
            return target.accessibilityActivate()
        }
    }
}
