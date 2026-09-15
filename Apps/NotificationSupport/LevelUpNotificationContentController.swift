import IronroadCore
import SwiftUI
import UIKit
@preconcurrency import UserNotifications
@preconcurrency import UserNotificationsUI

final class LevelUpNotificationContentController: UIViewController, UNNotificationContentExtension {
    private var host: UIHostingController<LevelUpNotificationContentView>?
    private(set) var preview: LevelUpNotificationPreview?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: LevelUpNotificationContentView(preview: nil, title: "", bodyText: ""))
        host.view.backgroundColor = .clear
        host.sizingOptions = .preferredContentSize
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        self.host = host
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (controller: LevelUpNotificationContentController, _: UITraitCollection) in
            controller.updatePreferredSize()
        }
    }

    func didReceive(_ notification: UNNotification) { display(notification.request.content) }

    func display(_ content: UNNotificationContent) {
        loadViewIfNeeded()
        preview = LevelUpNotificationPreview.parse(userInfo: content.userInfo, title: content.title,
            body: content.body, categoryIdentifier: content.categoryIdentifier)
        host?.rootView = .init(preview: preview, title: content.title, bodyText: content.body)
        updatePreferredSize()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updatePreferredSize()
    }

    override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        updatePreferredSize()
    }

    private func updatePreferredSize() {
        guard let host else { return }
        let width = view.bounds.width > 0 ? view.bounds.width : 360
        let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        let fitted = CGSize(width: width, height: ceil(size.height))
        if preferredContentSize != fitted { preferredContentSize = fitted }
    }
}

private struct LevelUpNotificationContentView: View {
    let preview: LevelUpNotificationPreview?
    let title: String
    let bodyText: String

    var body: some View {
        Group {
            if let preview {
                LevelUpNotice(subject: preview.subject, title: preview.title, bodyText: preview.body,
                              iconSize: 64, bodyLineLimit: nil)
                    .padding(8)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline)
                    Text(bodyText).font(.body)
                }
                .foregroundStyle(.primary)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("notification.level-up.content")
    }
}
