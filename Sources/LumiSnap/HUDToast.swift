import Foundation
import AppKit
import LumiSnapCore

/// Crisp dark-locked translucent floating HUD toast for unobtrusive snap & status feedback.
@MainActor
public final class FloatingHUDToast {
    private static var currentPanel: NSPanel?
    private static var dismissWorkItem: DispatchWorkItem?

    public static func show(
        _ message: String,
        icon: String = "rectangle.split.2x1",
        tint: NSColor = .white,
        duration: TimeInterval = 1.6
    ) {
        dismissWorkItem?.cancel()
        currentPanel?.orderOut(nil)
        currentPanel = nil

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 42),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let visual = NSVisualEffectView()
        visual.material = .hudWindow
        visual.blendingMode = .behindWindow
        visual.state = .active
        visual.appearance = NSAppearance(named: .darkAqua)
        visual.wantsLayer = true
        visual.layer?.cornerRadius = 18
        visual.layer?.masksToBounds = true
        visual.layer?.borderWidth = 0.8
        visual.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        visual.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let sym = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13.5, weight: .semibold)) {
            let iv = NSImageView(image: sym)
            iv.contentTintColor = tint
            stack.addArrangedSubview(iv)
        }

        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        stack.addArrangedSubview(label)

        visual.addSubview(stack)
        panel.contentView = visual

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
            stack.topAnchor.constraint(equalTo: visual.topAnchor),
            stack.bottomAnchor.constraint(equalTo: visual.bottomAnchor),
            visual.heightAnchor.constraint(greaterThanOrEqualToConstant: 36)
        ])

        visual.layoutSubtreeIfNeeded()
        let fitting = visual.fittingSize
        let width = min(max(fitting.width, 140), 460)
        let height = max(fitting.height, 36)

        // Position near top-center of the active screen containing mouse cursor
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: (vf.midX - width / 2).rounded(),
            y: (vf.maxY - height - 28).rounded()
        )
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reduceMotion ? 1.0 : 0.0
        panel.orderFrontRegardless()
        currentPanel = panel

        if !reduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                panel.animator().alphaValue = 1.0
            }
        }

        let work = DispatchWorkItem { [weak panel] in
            guard let panel else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                panel.orderOut(nil)
                if currentPanel === panel { currentPanel = nil }
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.18
                    panel.animator().alphaValue = 0.0
                }, completionHandler: {
                    Task { @MainActor in
                        panel.orderOut(nil)
                        if currentPanel === panel { currentPanel = nil }
                    }
                })
            }
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
