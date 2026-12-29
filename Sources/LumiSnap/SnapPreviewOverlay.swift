import Foundation
import AppKit
import LumiSnapCore

/// Focusless native frosted-glass snap drop-target preview panel.
/// Locks to `.darkAqua` with vibrant translucency and crisp accent borders so it reads clearly
/// over both light and dark desktop wallpapers and apps, across primary and negative-X displays.
@MainActor
public final class SnapPreviewOverlay {
    public static let shared = SnapPreviewOverlay()

    private let panel: NSPanel
    private let visualView: NSVisualEffectView
    private let tintLayer = CALayer()
    private let badgeContainer: NSView
    private let badgeIcon: NSImageView
    private let badgeLabel: NSTextField

    private var currentQuartzFrame: CGRect?
    private var isShown = false

    private init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false

        visualView = NSVisualEffectView()
        visualView.material = .hudWindow
        visualView.blendingMode = .behindWindow
        visualView.state = .active
        visualView.appearance = NSAppearance(named: .darkAqua)
        visualView.wantsLayer = true
        visualView.layer?.cornerRadius = 14
        visualView.layer?.masksToBounds = true
        visualView.layer?.borderWidth = 1.5
        visualView.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor
        visualView.autoresizingMask = [.width, .height]

        tintLayer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
        tintLayer.cornerRadius = 14
        visualView.layer?.addSublayer(tintLayer)

        // Centered action indicator pill
        badgeContainer = NSView()
        badgeContainer.wantsLayer = true
        badgeContainer.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.46).cgColor
        badgeContainer.layer?.cornerRadius = 15
        badgeContainer.layer?.borderWidth = 0.8
        badgeContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
        badgeContainer.translatesAutoresizingMaskIntoConstraints = false

        let badgeStack = NSStackView()
        badgeStack.orientation = .horizontal
        badgeStack.alignment = .centerY
        badgeStack.spacing = 7
        badgeStack.edgeInsets = NSEdgeInsets(top: 6, left: 13, bottom: 6, right: 14)
        badgeStack.translatesAutoresizingMaskIntoConstraints = false

        badgeIcon = NSImageView()
        badgeIcon.contentTintColor = .white
        badgeIcon.translatesAutoresizingMaskIntoConstraints = false
        badgeStack.addArrangedSubview(badgeIcon)

        badgeLabel = NSTextField(labelWithString: "")
        badgeLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        badgeLabel.textColor = .white
        badgeStack.addArrangedSubview(badgeLabel)

        badgeContainer.addSubview(badgeStack)
        visualView.addSubview(badgeContainer)

        NSLayoutConstraint.activate([
            badgeStack.leadingAnchor.constraint(equalTo: badgeContainer.leadingAnchor),
            badgeStack.trailingAnchor.constraint(equalTo: badgeContainer.trailingAnchor),
            badgeStack.topAnchor.constraint(equalTo: badgeContainer.topAnchor),
            badgeStack.bottomAnchor.constraint(equalTo: badgeContainer.bottomAnchor),
            badgeContainer.centerXAnchor.constraint(equalTo: visualView.centerXAnchor),
            badgeContainer.centerYAnchor.constraint(equalTo: visualView.centerYAnchor)
        ])

        panel.contentView = visualView
    }

    public var isVisible: Bool {
        isShown && panel.isVisible
    }

    /// Shows or smoothly transitions the frosted-glass drop preview to `quartzFrame`.
    public func show(quartzFrame: CGRect, action: SnapAction, primaryHeight: CGFloat) {
        let appKitRect = LayoutGeometry.quartzRectToAppKit(quartzFrame, primaryHeight: primaryHeight)
        // Slight visual inset (4pt) so the preview feels crisp and buoyant inside the drop zone
        let previewRect = appKitRect.insetBy(dx: 4, dy: 4)
        guard previewRect.width > 20, previewRect.height > 20 else { return }

        badgeLabel.stringValue = action.title
        badgeIcon.image = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: action.title)?
            .withSymbolConfiguration(.init(pointSize: 13.5, weight: .semibold))

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !isShown {
            currentQuartzFrame = quartzFrame
            isShown = true
            panel.setFrame(previewRect, display: true)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            tintLayer.frame = visualView.bounds
            CATransaction.commit()

            panel.alphaValue = reduceMotion ? 1.0 : 0.0
            panel.orderFrontRegardless()

            if !reduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1.0
                }
            }
        } else if currentQuartzFrame != quartzFrame {
            currentQuartzFrame = quartzFrame
            if reduceMotion {
                panel.setFrame(previewRect, display: true)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                tintLayer.frame = visualView.bounds
                CATransaction.commit()
            } else {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().setFrame(previewRect, display: true)
                }
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.14)
                tintLayer.frame = NSRect(origin: .zero, size: previewRect.size)
                CATransaction.commit()
            }
        }
    }

    public func hide(animated: Bool = true) {
        guard isShown else { return }
        isShown = false
        currentQuartzFrame = nil

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !animated || reduceMotion {
            panel.orderOut(nil)
            return
        }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.11
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isShown else { return }
                self.panel.orderOut(nil)
            }
        })
    }
}
