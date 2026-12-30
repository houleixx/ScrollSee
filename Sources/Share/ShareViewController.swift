import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let message = UILabel()
    private let address = UILabel()
    private lazy var send = UIButton(type: .system, primaryAction: UIAction(title: tr("发送到 ScrollSee")) { [weak self] _ in
        self?.submit()
    })
    private lazy var cancel = UIButton(type: .system, primaryAction: UIAction(title: tr("取消")) { [weak self] _ in
        self?.extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
    })
    private var url: URL?
    private var sent = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .scrollPage
        let title = UILabel()
        title.text = tr("ScrollSee 网页截图")
        title.font = .preferredFont(forTextStyle: .title2)
        title.textAlignment = .center
        message.text = tr("正在读取网页链接…")
        message.font = .preferredFont(forTextStyle: .body)
        message.numberOfLines = 0
        address.font = .preferredFont(forTextStyle: .footnote)
        address.textColor = .secondaryLabel
        address.numberOfLines = 3
        address.lineBreakMode = .byTruncatingMiddle
        send.configuration = .filled()
        send.configuration?.title = tr("发送到 ScrollSee")
        send.isEnabled = false
        updatePalette()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: ShareViewController, _) in
            controller.updatePalette()
        }
        let stack = UIStackView(arrangedSubviews: [title, message, address, send, cancel])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            send.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }) else {
            message.text = tr("未找到可用的网页链接。")
            return
        }
        provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] item, _ in
            let text = (item as? URL)?.absoluteString ?? (item as? String)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.url = text.flatMap(WebLinkInbox.validatedURL)
                self.address.text = self.url?.absoluteString
                self.send.isEnabled = self.url != nil
                self.message.text = self.url == nil ? tr("仅支持 HTTP 或 HTTPS 网页。") : tr("将此网页链接发送到 ScrollSee，在应用内截取整页。")
            }
        }
    }

    private func updatePalette() {
        let dark = traitCollection.userInterfaceStyle == .dark
        send.configuration?.baseBackgroundColor = .scrollMint
        send.configuration?.baseForegroundColor = .scrollInk
        send.configuration?.background.strokeColor = .scrollButtonEdge
        send.configuration?.background.strokeWidth = 1
        cancel.tintColor = dark ? .scrollDismiss : nil
    }

    private func submit() {
        if sent {
            extensionContext?.completeRequest(returningItems: nil)
            return
        }
        guard let url, let root = Inbox.root else {
            message.text = tr("无法访问共享容器，请检查应用安装与签名。")
            return
        }
        do {
            try WebLinkInbox.enqueue(url, in: root)
            sent = true
            address.text = nil
            message.text = tr("已接收网页。请打开 ScrollSee，应用会自动载入此网页。")
            send.configuration?.title = tr("完成")
            cancel.isHidden = true
        } catch {
            message.text = tr("发送失败，请重试。")
        }
    }
}
