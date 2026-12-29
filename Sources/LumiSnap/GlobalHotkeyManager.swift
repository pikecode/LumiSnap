import Foundation
import Carbon
import LumiSnapCore

/// System-wide global hotkey manager backed by Carbon `RegisterEventHotKey`.
/// Supports built-in `SnapAction`s, custom layout zones (`CustomZone`), and one-click `WorkspacePreset`s.
public final class GlobalHotkeyManager {
    public static let shared = GlobalHotkeyManager()
    public static let statusDidChangeNotification = Notification.Name("LumiSnapHotkeyStatusDidChange")

    public var onActionTriggered: ((SnapAction) -> Void)?
    public var onCustomZoneTriggered: ((CustomZone) -> Void)?
    public var onWorkspaceTriggered: ((WorkspacePreset) -> Void)?

    public private(set) var failedActions: Set<SnapAction> = []
    public private(set) var failedCustomZoneIDs: Set<UUID> = []
    public private(set) var failedWorkspaceIDs: Set<UUID> = []

    public var hasAnyFailures: Bool {
        !failedActions.isEmpty || !failedCustomZoneIDs.isEmpty || !failedWorkspaceIDs.isEmpty
    }

    private enum HotkeyTarget {
        case snapAction(SnapAction)
        case customZone(CustomZone)
        case workspace(WorkspacePreset)
    }

    private var eventHandlerRef: EventHandlerRef?
    private var registeredRefs: [UInt32: EventHotKeyRef] = [:]
    private var idToTarget: [UInt32: HotkeyTarget] = [:]
    private var isSuspended = false

    // FourCharCode "LMSP"
    private let signature: OSType = 0x4C4D5350

    private init() {
        installEventHandler()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: AppSettingsStore.shortcutsDidChangeNotification,
            object: nil
        )
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    @objc private func handleSettingsChanged() {
        if !isSuspended {
            reloadFromSettings()
        }
    }

    public func reloadFromSettings() {
        unregisterAll()
        failedActions.removeAll()
        failedCustomZoneIDs.removeAll()
        failedWorkspaceIDs.removeAll()
        guard !isSuspended else { return }

        let store = AppSettingsStore.shared

        // 1. Built-in snap actions (IDs 101..199)
        for action in SnapAction.allCases {
            guard let combo = store.combo(for: action) else { continue }
            if !register(combo: combo, id: action.hotKeyID, target: .snapAction(action)) {
                failedActions.insert(action)
            }
        }

        // 2. Custom layout zone shortcuts (IDs 1000+)
        var nextZoneID: UInt32 = 1000
        for layout in store.customLayouts {
            for zone in layout.zones {
                guard let combo = zone.shortcut else { continue }
                let id = nextZoneID
                nextZoneID += 1
                if !register(combo: combo, id: id, target: .customZone(zone)) {
                    failedCustomZoneIDs.insert(zone.id)
                }
            }
        }

        // 3. Workspace shortcuts (IDs 2000+)
        var nextWorkspaceID: UInt32 = 2000
        for workspace in store.workspaces {
            guard let combo = workspace.shortcut else { continue }
            let id = nextWorkspaceID
            nextWorkspaceID += 1
            if !register(combo: combo, id: id, target: .workspace(workspace)) {
                failedWorkspaceIDs.insert(workspace.id)
            }
        }

        NotificationCenter.default.post(name: Self.statusDidChangeNotification, object: nil)
    }

    public func suspend() {
        isSuspended = true
        unregisterAll()
    }

    public func resume() {
        isSuspended = false
        reloadFromSettings()
    }

    @discardableResult
    private func register(combo: KeyCombo, id: UInt32, target: HotkeyTarget) -> Bool {
        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            registeredRefs[id] = ref
            idToTarget[id] = target
            return true
        }
        return false
    }

    private func unregisterAll() {
        for (_, ref) in registeredRefs {
            UnregisterEventHotKey(ref)
        }
        registeredRefs.removeAll()
        idToTarget.removeAll()
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, eventRef, userData -> OSStatus in
            guard let eventRef, let userData else {
                return OSStatus(eventNotHandledErr)
            }
            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if err == noErr, hotKeyID.signature == manager.signature,
               let target = manager.idToTarget[hotKeyID.id] {
                DispatchQueue.main.async {
                    switch target {
                    case .snapAction(let action):
                        manager.onActionTriggered?(action)
                    case .customZone(let zone):
                        manager.onCustomZoneTriggered?(zone)
                    case .workspace(let workspace):
                        manager.onWorkspaceTriggered?(workspace)
                    }
                }
                return noErr
            }
            return OSStatus(eventNotHandledErr)
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }
}
