import AppKit

/// A borderless floating panel used for the sidebar hover details.
///
/// GPUI content is painted below the native `AVPlayer` view, so a card drawn
/// in the GPUI tree disappears whenever it overlaps the video. A separate
/// window is above every app view and cannot be clipped by the player.
@MainActor
private final class HoverCardPanel: NSPanel {
    private let titleLabel = NSTextField(labelWithString: "")
    private let bodyLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 90),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        // `hidesOnDeactivate` restores the panel automatically when the app
        // becomes active again, which re-showed the last hovered card on
        // focus. Hide it explicitly on resign instead.
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        isReleasedWhenClosed = false
        isRestorable = false
        restorationClass = nil

        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(
            srgbRed: 0.09,
            green: 0.09,
            blue: 0.11,
            alpha: 0.97
        ).cgColor
        container.layer?.cornerRadius = 8
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor(white: 0.28, alpha: 1).cgColor

        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail

        bodyLabel.font = .systemFont(ofSize: 12)
        bodyLabel.textColor = NSColor(white: 0.92, alpha: 1)
        bodyLabel.maximumNumberOfLines = 2
        bodyLabel.preferredMaxLayoutWidth = 276
        bodyLabel.lineBreakMode = .byTruncatingTail

        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = NSColor(white: 0.62, alpha: 1)
        detailLabel.maximumNumberOfLines = 1
        detailLabel.lineBreakMode = .byTruncatingTail

        for label in [titleLabel, bodyLabel, detailLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            label.isSelectable = false
            container.addSubview(label)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            titleLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            bodyLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            bodyLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            detailLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            detailLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            detailLabel.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 6),
            detailLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
        ])
        contentView = container
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidResignActive),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
    }

    @objc private func appDidResignActive() {
        HoverCard.panel?.destroy()
        HoverCard.panel = nil
    }

    var isVisibleNow: Bool {
        isVisible
    }

    /// Positions the panel near a point given in the main window's content
    /// coordinates with a top-left origin, flipping it when it would leave the
    /// screen.
    func show(near point: NSPoint, in window: NSWindow, title: String, body: String, detail: String) {
        titleLabel.stringValue = title
        bodyLabel.stringValue = body
        detailLabel.stringValue = detail
        let width: CGFloat = 300
        let height: CGFloat = 88
        setFrame(NSRect(origin: frame.origin, size: NSSize(width: width, height: height)), display: true)

        guard let contentView = window.contentView else { return }
        let pointInWindow = NSPoint(x: point.x, y: contentView.bounds.height - point.y)
        let screenPoint = window.convertPoint(toScreen: pointInWindow)
        var origin = NSPoint(x: screenPoint.x + 14, y: screenPoint.y - height - 12)
        if let screen = window.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            if origin.x + width > visible.maxX - 8 {
                origin.x = screenPoint.x - width - 14
            }
            if origin.y < visible.minY + 8 {
                origin.y = screenPoint.y + 12
            }
            if origin.y + height > visible.maxY - 8 {
                origin.y = visible.maxY - height - 8
            }
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - width - 8)
        }
        setFrameOrigin(origin)
        orderFrontRegardless()
    }

    func hide() {
        orderOut(nil)
    }

    /// Tears the panel down completely. A window that no longer exists cannot
    /// be restored by AppKit when the app becomes active again.
    func destroy() {
        orderOut(nil)
        close()
    }
}

@MainActor
private enum HoverCard {
    static var panel: HoverCardPanel?

}

@_cdecl("kick_hover_card_show")
public func kickHoverCardShow(
    _ x: Double,
    _ y: Double,
    _ titleCString: UnsafePointer<CChar>?,
    _ bodyCString: UnsafePointer<CChar>?,
    _ detailCString: UnsafePointer<CChar>?
) {
    guard Thread.isMainThread else { return }
    let title = titleCString.map { String(cString: $0) } ?? ""
    let body = bodyCString.map { String(cString: $0) } ?? ""
    let detail = detailCString.map { String(cString: $0) } ?? ""
    MainActor.assumeIsolated {
        // The hover panel itself is a visible window; excluding panels keeps
        // the anchor on the real app window.
        let anchor = NSApp.mainWindow
            ?? NSApp.windows.first { !($0 is NSPanel) && $0.isVisible && $0.contentView != nil }
        guard NSApp.isActive, let window = anchor else { return }
        let panel = HoverCard.panel ?? HoverCardPanel()
        HoverCard.panel = panel
        panel.show(
            near: NSPoint(x: x, y: y),
            in: window,
            title: title,
            body: body,
            detail: detail
        )
    }
}

@_cdecl("kick_hover_card_hide")
public func kickHoverCardHide() {
    guard Thread.isMainThread else { return }
    MainActor.assumeIsolated {
        HoverCard.panel?.destroy()
        HoverCard.panel = nil
    }
}
