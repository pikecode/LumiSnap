import Foundation
import AppKit
import LumiSnapCore

/// Focusless native frosted-glass snap drop-target preview panel + interactive Custom Layout Grid overlay.
/// Locks to `.darkAqua` with vibrant translucency and crisp accent borders so it reads clearly
/// over both light and dark desktop wallpapers and apps, across primary and negative-X displays.
@MainActor
public final class SnapPreviewOverlay {
    public static let shared = SnapPreviewOverlay()

    // Single-zone frosted drop preview panel
    private let panel: NSPanel
    private let visualView: NSVisualEffectView
    private let tintLayer = CALayer()
    private let badgeContainer: NSView
    private let badgeIcon: NSImageView
    private let badgeLabel: NSTextField

    private var currentQuartzFrame: CGRect?
    private var isShown = false

    // Multi-zone custom layout grid overlay panel
    private let gridPanel: NSPanel
    private let gridCanvasView: CustomGridCanvasView
    private var isGridShown = false
    private var currentGridDisplayID: UInt32?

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

        // Custom Layout Grid Overlay
        gridPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        gridPanel.isOpaque = false
        gridPanel.backgroundColor = .clear
        gridPanel.level = .floating
        gridPanel.ignoresMouseEvents = true
        gridPanel.hasShadow = false
        gridPanel.appearance = NSAppearance(named: .darkAqua)
        gridPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        gridPanel.hidesOnDeactivate = false

        gridCanvasView = CustomGridCanvasView()
        gridCanvasView.autoresizingMask = [.width, .height]
        gridPanel.contentView = gridCanvasView
    }

    public var isVisible: Bool {
        isShown && panel.isVisible
    }

    public var isGridVisible: Bool {
        isGridShown && gridPanel.isVisible
    }

    // MARK: - Single Drop-Target Preview

    public func show(quartzFrame: CGRect, action: SnapAction, primaryHeight: CGFloat) {
        show(quartzFrame: quartzFrame, title: action.title, symbolName: action.symbolName, primaryHeight: primaryHeight)
    }

    public func show(quartzFrame: CGRect, title: String, symbolName: String, primaryHeight: CGFloat) {
        hideCustomGrid(animated: false)
        let appKitRect = LayoutGeometry.quartzRectToAppKit(quartzFrame, primaryHeight: primaryHeight)
        let previewRect = appKitRect.insetBy(dx: 4, dy: 4)
        guard previewRect.width > 20, previewRect.height > 20 else { return }

        badgeLabel.stringValue = title
        badgeIcon.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)?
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

    // MARK: - Custom Layout Grid Overlay

    public func showCustomGrid(
        template: CustomLayoutTemplate,
        hoveredZoneID: UUID?,
        on display: DisplayDescriptor,
        primaryHeight: CGFloat,
        gaps: GapConfiguration
    ) {
        hide(animated: false)

        let visibleQuartz = LayoutGeometry.visibleQuartzFrame(for: display, primaryHeight: primaryHeight)
        let visibleAppKit = display.visibleFrame
        guard visibleAppKit.width > 40, visibleAppKit.height > 40 else { return }

        // Compute each zone's local AppKit rect inside `visibleAppKit`
        var tiles: [CustomGridCanvasView.Tile] = []
        for zone in template.zones {
            let qRect = LayoutGeometry.targetQuartzRect(
                for: zone.normalizedRect,
                in: display,
                primaryHeight: primaryHeight,
                gaps: gaps,
                isMaximizeAction: zone.normalizedRect.isFullScreen
            )
            // Convert Quartz rect -> local flipped/unflipped AppKit rect relative to visibleAppKit
            let appKitRect = LayoutGeometry.quartzRectToAppKit(qRect, primaryHeight: primaryHeight)
            let localRect = NSRect(
                x: appKitRect.minX - visibleAppKit.minX,
                y: appKitRect.minY - visibleAppKit.minY,
                width: appKitRect.width,
                height: appKitRect.height
            ).insetBy(dx: 6, dy: 6)

            // Guard against degenerate visibleQuartz
            if visibleQuartz.width > 0 && localRect.width > 16 && localRect.height > 16 {
                tiles.append(.init(
                    id: zone.id,
                    title: zone.name,
                    subtitle: zone.percentageSummary,
                    rect: localRect,
                    isHovered: zone.id == hoveredZoneID
                ))
            }
        }

        if currentGridDisplayID != display.id || !isGridShown {
            currentGridDisplayID = display.id
            gridPanel.setFrame(visibleAppKit, display: true)
        }
        gridCanvasView.update(layoutName: template.name, tiles: tiles)

        if !isGridShown {
            isGridShown = true
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            gridPanel.alphaValue = reduceMotion ? 1.0 : 0.0
            gridPanel.orderFrontRegardless()
            if !reduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    gridPanel.animator().alphaValue = 1.0
                }
            }
        }
    }

    public func hideCustomGrid(animated: Bool = true) {
        guard isGridShown else { return }
        isGridShown = false
        currentGridDisplayID = nil

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !animated || reduceMotion {
            gridPanel.orderOut(nil)
            return
        }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.11
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            gridPanel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isGridShown else { return }
                self.gridPanel.orderOut(nil)
            }
        })
    }

    public func hideAll(animated: Bool = false) {
        hide(animated: animated)
        hideCustomGrid(animated: animated)
    }
}

// MARK: - Custom Grid Overlay Canvas

private final class CustomGridCanvasView: NSView {
    struct Tile {
        let id: UUID
        let title: String
        let subtitle: String
        let rect: NSRect
        let isHovered: Bool
    }

    private var layoutName: String = ""
    private var tiles: [Tile] = []

    func update(layoutName: String, tiles: [Tile]) {
        self.layoutName = layoutName
        self.tiles = tiles
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Subtle scrim across the display so tiles pop clearly on light or dark wallpaper
        NSColor.black.withAlphaComponent(0.18).setFill()
        bounds.fill()

        for tile in tiles {
            let path = NSBezierPath(roundedRect: tile.rect, xRadius: 14, yRadius: 14)

            if tile.isHovered {
                NSColor.controlAccentColor.withAlphaComponent(0.32).setFill()
                path.fill()
                NSColor.controlAccentColor.withAlphaComponent(0.95).setStroke()
                path.lineWidth = 2.4
                path.stroke()
            } else {
                NSColor(white: 0.12, alpha: 0.56).setFill()
                path.fill()
                NSColor.white.withAlphaComponent(0.28).setStroke()
                path.lineWidth = 1.2
                path.stroke()
            }

            // Centered pill with zone title + percentage
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.80)
            ]

            let titleStr = NSAttributedString(string: tile.title, attributes: titleAttrs)
            let subStr = NSAttributedString(string: tile.subtitle, attributes: subAttrs)
            let tSize = titleStr.size()
            let sSize = subStr.size()

            let pillW = max(tSize.width, sSize.width) + 32
            let pillH = tSize.height + sSize.height + 18
            let pillRect = NSRect(
                x: tile.rect.midX - pillW / 2,
                y: tile.rect.midY - pillH / 2,
                width: pillW,
                height: pillH
            )
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 12, yRadius: 12)
            let pillBg = tile.isHovered
                ? NSColor.controlAccentColor.withAlphaComponent(0.86)
                : NSColor.black.withAlphaComponent(0.55)
            pillBg.setFill()
            pillPath.fill()
            NSColor.white.withAlphaComponent(tile.isHovered ? 0.35 : 0.18).setStroke()
            pillPath.lineWidth = 0.8
            pillPath.stroke()

            titleStr.draw(at: NSPoint(x: pillRect.midX - tSize.width / 2, y: pillRect.maxY - tSize.height - 7))
            subStr.draw(at: NSPoint(x: pillRect.midX - sSize.width / 2, y: pillRect.minY + 7))
        }

        // Top template banner pill
        if !layoutName.isEmpty {
            let bannerAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let text = L10n.tr("自定义布局 · \(layoutName)（松开即吸附 · ESC 取消）", "Custom Layout · \(layoutName) (Release to Snap · ESC to Cancel)")
            let attr = NSAttributedString(string: text, attributes: bannerAttrs)
            let sz = attr.size()
            let rect = NSRect(
                x: bounds.midX - (sz.width + 26) / 2,
                y: bounds.maxY - sz.height - 28,
                width: sz.width + 26,
                height: sz.height + 12
            )
            let p = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
            NSColor.black.withAlphaComponent(0.72).setFill()
            p.fill()
            NSColor.white.withAlphaComponent(0.22).setStroke()
            p.lineWidth = 0.8
            p.stroke()
            attr.draw(at: NSPoint(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2))
        }
    }
}
