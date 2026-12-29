import Foundation
import AppKit

/// Carbon modifier masks mirrored so LumiSnapCore stays lightweight and testable.
public enum CarbonModifierMask {
    public static let command: UInt32 = 1 << 8     // cmdKey (256)
    public static let shift: UInt32   = 1 << 9     // shiftKey (512)
    public static let option: UInt32  = 1 << 11    // optionKey (2048)
    public static let control: UInt32 = 1 << 12    // controlKey (4096)
}

public struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    public static func from(event: NSEvent) -> KeyCombo? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let modifiers = carbonModifiers(from: flags)
        // Require at least one modifier so single keys never hijack normal typing
        guard modifiers != 0 else { return nil }
        let code = UInt32(event.keyCode)
        guard KeyCodeMapper.symbol(for: code) != nil else { return nil }
        return KeyCombo(keyCode: code, carbonModifiers: modifiers)
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= CarbonModifierMask.command }
        if flags.contains(.shift)   { result |= CarbonModifierMask.shift }
        if flags.contains(.option)  { result |= CarbonModifierMask.option }
        if flags.contains(.control) { result |= CarbonModifierMask.control }
        return result
    }

    public var displayString: String {
        var parts: [String] = []
        if (carbonModifiers & CarbonModifierMask.control) != 0 { parts.append("⌃") }
        if (carbonModifiers & CarbonModifierMask.option) != 0  { parts.append("⌥") }
        if (carbonModifiers & CarbonModifierMask.shift) != 0   { parts.append("⇧") }
        if (carbonModifiers & CarbonModifierMask.command) != 0 { parts.append("⌘") }
        let keyName = KeyCodeMapper.symbol(for: keyCode) ?? "Key(\(keyCode))"
        parts.append(keyName)
        return parts.joined()
    }

    /// Key equivalent string suitable for `NSMenuItem.keyEquivalent` so macOS renders native right-aligned shortcuts.
    public var menuKeyEquivalent: String {
        KeyCodeMapper.menuKeyEquivalent(for: keyCode) ?? ""
    }

    /// Modifier flags suitable for `NSMenuItem.keyEquivalentModifierMask`.
    public var menuModifierMask: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if (carbonModifiers & CarbonModifierMask.command) != 0 { flags.insert(.command) }
        if (carbonModifiers & CarbonModifierMask.shift) != 0   { flags.insert(.shift) }
        if (carbonModifiers & CarbonModifierMask.option) != 0  { flags.insert(.option) }
        if (carbonModifiers & CarbonModifierMask.control) != 0 { flags.insert(.control) }
        return flags
    }
}

public enum KeyCodeMapper {
    private static let map: [UInt32: String] = [
        0x00: "A", 0x01: "S", 0x02: "D", 0x03: "F", 0x04: "H", 0x05: "G", 0x06: "Z",
        0x07: "X", 0x08: "C", 0x09: "V", 0x0B: "B", 0x0C: "Q", 0x0D: "W", 0x0E: "E",
        0x0F: "R", 0x10: "Y", 0x11: "T", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4",
        0x16: "6", 0x17: "5", 0x18: "=", 0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8",
        0x1D: "0", 0x1E: "]", 0x1F: "O", 0x20: "U", 0x21: "[", 0x22: "I", 0x23: "P",
        0x25: "L", 0x26: "J", 0x27: "'", 0x28: "K", 0x29: ";", 0x2A: "\\", 0x2B: ",",
        0x2C: "/", 0x2D: "N", 0x2E: "M", 0x2F: ".", 0x31: "Space", 0x32: "`",
        0x24: "↩", 0x30: "⇥", 0x33: "⌫",
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
        0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
        0x7B: "←", 0x7C: "→", 0x7D: "↓", 0x7E: "↑"
    ]

    public static func symbol(for keyCode: UInt32) -> String? {
        map[keyCode]
    }

    public static func menuKeyEquivalent(for keyCode: UInt32) -> String? {
        switch keyCode {
        case 0x31: return " "
        case 0x24: return "\r"
        case 0x30: return "\t"
        case 0x33: return "\u{08}"
        case 0x7A: return String(UnicodeScalar(NSF1FunctionKey)!)
        case 0x78: return String(UnicodeScalar(NSF2FunctionKey)!)
        case 0x63: return String(UnicodeScalar(NSF3FunctionKey)!)
        case 0x76: return String(UnicodeScalar(NSF4FunctionKey)!)
        case 0x60: return String(UnicodeScalar(NSF5FunctionKey)!)
        case 0x61: return String(UnicodeScalar(NSF6FunctionKey)!)
        case 0x62: return String(UnicodeScalar(NSF7FunctionKey)!)
        case 0x64: return String(UnicodeScalar(NSF8FunctionKey)!)
        case 0x65: return String(UnicodeScalar(NSF9FunctionKey)!)
        case 0x6D: return String(UnicodeScalar(NSF10FunctionKey)!)
        case 0x67: return String(UnicodeScalar(NSF11FunctionKey)!)
        case 0x6F: return String(UnicodeScalar(NSF12FunctionKey)!)
        case 0x7B: return String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        case 0x7C: return String(UnicodeScalar(NSRightArrowFunctionKey)!)
        case 0x7D: return String(UnicodeScalar(NSDownArrowFunctionKey)!)
        case 0x7E: return String(UnicodeScalar(NSUpArrowFunctionKey)!)
        default:
            guard let sym = map[keyCode], sym.count == 1 else { return nil }
            return sym.lowercased()
        }
    }
}

public struct ExcludedAppEntry: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var bundleIdentifier: String
    public var displayName: String

    public var id: String { bundleIdentifier }

    public init(bundleIdentifier: String, displayName: String) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
    }
}

public final class AppSettingsStore: ObservableObject {
    public static let shared = AppSettingsStore()

    public static let shortcutsDidChangeNotification = Notification.Name("LumiSnapShortcutsDidChange")
    public static let settingsDidChangeNotification = Notification.Name("LumiSnapSettingsDidChange")

    private let defaults: UserDefaults
    private let shortcutsKey = "lumisnap.shortcuts.v1"
    private let excludedAppsKey = "lumisnap.excludedApps.v1"
    private let customLayoutsKey = "lumisnap.customLayouts.v1"
    private let activeCustomLayoutKey = "lumisnap.activeCustomLayoutID.v1"
    private let workspacesKey = "lumisnap.workspaces.v1"

    @Published public var shortcuts: [SnapAction: KeyCombo] {
        didSet {
            saveShortcuts()
            NotificationCenter.default.post(name: Self.shortcutsDidChangeNotification, object: nil)
        }
    }

    @Published public var outerPadding: CGFloat {
        didSet {
            let clamped = max(0, min(24, outerPadding.rounded()))
            if clamped != outerPadding { outerPadding = clamped; return }
            defaults.set(Double(outerPadding), forKey: "lumisnap.outerPadding")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var innerGap: CGFloat {
        didSet {
            let clamped = max(0, min(24, innerGap.rounded()))
            if clamped != innerGap { innerGap = clamped; return }
            defaults.set(Double(innerGap), forKey: "lumisnap.innerGap")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var ignoreOuterPaddingWhenMaximized: Bool {
        didSet {
            defaults.set(ignoreOuterPaddingWhenMaximized, forKey: "lumisnap.ignoreOuterPaddingWhenMaximized")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var dragSnapEnabled: Bool {
        didSet {
            defaults.set(dragSnapEnabled, forKey: "lumisnap.dragSnapEnabled")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var showSnapPreview: Bool {
        didSet {
            defaults.set(showSnapPreview, forKey: "lumisnap.showSnapPreview")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var bottomEdgeMode: BottomEdgeSnapMode {
        didSet {
            defaults.set(bottomEdgeMode.rawValue, forKey: "lumisnap.bottomEdgeMode")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var cycleOnRepeatedShortcut: Bool {
        didSet {
            defaults.set(cycleOnRepeatedShortcut, forKey: "lumisnap.cycleOnRepeatedShortcut")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var showHUDFeedback: Bool {
        didSet {
            defaults.set(showHUDFeedback, forKey: "lumisnap.showHUDFeedback")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var excludedApps: [ExcludedAppEntry] {
        didSet {
            saveExcludedApps()
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var appLanguage: AppLanguage {
        didSet {
            defaults.set(appLanguage.rawValue, forKey: L10n.defaultsKey)
            L10n.currentLanguage = appLanguage
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    // MARK: - Phase 2: Custom Layouts

    @Published public var customLayouts: [CustomLayoutTemplate] {
        didSet {
            saveCustomLayouts()
            NotificationCenter.default.post(name: Self.shortcutsDidChangeNotification, object: nil)
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var activeCustomLayoutID: UUID? {
        didSet {
            defaults.set(activeCustomLayoutID?.uuidString, forKey: activeCustomLayoutKey)
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var customGridModifier: CustomGridTriggerModifier {
        didSet {
            defaults.set(customGridModifier.rawValue, forKey: "lumisnap.customGridModifier")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    // MARK: - Phase 2: Modifier Move & Resize

    @Published public var modifierMoveEnabled: Bool {
        didSet {
            defaults.set(modifierMoveEnabled, forKey: "lumisnap.modifierMoveEnabled")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var modifierMovePreset: ModifierChordPreset {
        didSet {
            defaults.set(modifierMovePreset.rawValue, forKey: "lumisnap.modifierMovePreset")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var modifierResizeEnabled: Bool {
        didSet {
            defaults.set(modifierResizeEnabled, forKey: "lumisnap.modifierResizeEnabled")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var modifierResizePreset: ModifierChordPreset {
        didSet {
            defaults.set(modifierResizePreset.rawValue, forKey: "lumisnap.modifierResizePreset")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    @Published public var modifierDragRequiresMouseDown: Bool {
        didSet {
            defaults.set(modifierDragRequiresMouseDown, forKey: "lumisnap.modifierDragRequiresMouseDown")
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    // MARK: - Phase 2: Workspaces

    @Published public var workspaces: [WorkspacePreset] {
        didSet {
            saveWorkspaces()
            NotificationCenter.default.post(name: Self.shortcutsDidChangeNotification, object: nil)
            NotificationCenter.default.post(name: Self.settingsDidChangeNotification, object: nil)
        }
    }

    public var gapConfiguration: GapConfiguration {
        GapConfiguration(
            outerPadding: outerPadding,
            innerGap: innerGap,
            ignoreOuterPaddingWhenMaximized: ignoreOuterPaddingWhenMaximized
        )
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.object(forKey: "lumisnap.outerPadding") != nil {
            self.outerPadding = max(0, min(24, CGFloat(defaults.double(forKey: "lumisnap.outerPadding")).rounded()))
        } else {
            self.outerPadding = 0
        }

        if defaults.object(forKey: "lumisnap.innerGap") != nil {
            self.innerGap = max(0, min(24, CGFloat(defaults.double(forKey: "lumisnap.innerGap")).rounded()))
        } else {
            self.innerGap = 0
        }

        self.ignoreOuterPaddingWhenMaximized = defaults.bool(forKey: "lumisnap.ignoreOuterPaddingWhenMaximized")
        self.dragSnapEnabled = defaults.object(forKey: "lumisnap.dragSnapEnabled") as? Bool ?? true
        self.showSnapPreview = defaults.object(forKey: "lumisnap.showSnapPreview") as? Bool ?? true

        if let rawMode = defaults.string(forKey: "lumisnap.bottomEdgeMode"),
           let mode = BottomEdgeSnapMode(rawValue: rawMode) {
            self.bottomEdgeMode = mode
        } else {
            self.bottomEdgeMode = .thirds
        }

        self.cycleOnRepeatedShortcut = defaults.object(forKey: "lumisnap.cycleOnRepeatedShortcut") as? Bool ?? true
        self.showHUDFeedback = defaults.object(forKey: "lumisnap.showHUDFeedback") as? Bool ?? true

        if let langRaw = defaults.string(forKey: L10n.defaultsKey),
           let lang = AppLanguage(rawValue: langRaw) {
            self.appLanguage = lang
        } else {
            self.appLanguage = .system
        }

        if let data = defaults.data(forKey: excludedAppsKey),
           let decoded = try? JSONDecoder().decode([ExcludedAppEntry].self, from: data) {
            self.excludedApps = decoded
        } else {
            self.excludedApps = []
        }

        // Phase 2: Custom Layouts
        let loadedLayouts: [CustomLayoutTemplate]
        if let data = defaults.data(forKey: customLayoutsKey),
           let decoded = try? JSONDecoder().decode([CustomLayoutTemplate].self, from: data),
           !decoded.isEmpty {
            loadedLayouts = decoded
        } else {
            loadedLayouts = CustomLayoutTemplate.builtInPresets()
        }
        self.customLayouts = loadedLayouts

        if let rawID = defaults.string(forKey: activeCustomLayoutKey),
           let uuid = UUID(uuidString: rawID),
           loadedLayouts.contains(where: { $0.id == uuid }) {
            self.activeCustomLayoutID = uuid
        } else {
            self.activeCustomLayoutID = loadedLayouts.first?.id
        }

        if let rawMod = defaults.string(forKey: "lumisnap.customGridModifier"),
           let mod = CustomGridTriggerModifier(rawValue: rawMod) {
            self.customGridModifier = mod
        } else {
            self.customGridModifier = .option
        }

        // Phase 2: Modifier Move & Resize (default enabled: ⌃⌥ Move, ⌃⌥⇧ Resize)
        self.modifierMoveEnabled = defaults.object(forKey: "lumisnap.modifierMoveEnabled") as? Bool ?? true
        if let rawMove = defaults.string(forKey: "lumisnap.modifierMovePreset"),
           let preset = ModifierChordPreset(rawValue: rawMove) {
            self.modifierMovePreset = preset
        } else {
            self.modifierMovePreset = .controlOption
        }

        self.modifierResizeEnabled = defaults.object(forKey: "lumisnap.modifierResizeEnabled") as? Bool ?? true
        if let rawResize = defaults.string(forKey: "lumisnap.modifierResizePreset"),
           let preset = ModifierChordPreset(rawValue: rawResize) {
            self.modifierResizePreset = preset
        } else {
            self.modifierResizePreset = .controlOptionShift
        }

        self.modifierDragRequiresMouseDown = defaults.object(forKey: "lumisnap.modifierDragRequiresMouseDown") as? Bool ?? false

        // Phase 2: Workspaces
        if let data = defaults.data(forKey: workspacesKey),
           let decoded = try? JSONDecoder().decode([WorkspacePreset].self, from: data) {
            self.workspaces = decoded
        } else {
            self.workspaces = []
        }

        var loaded: [SnapAction: KeyCombo] = [:]
        if let data = defaults.data(forKey: shortcutsKey),
           let decoded = try? JSONDecoder().decode([String: KeyCombo].self, from: data) {
            for (k, v) in decoded {
                if let action = SnapAction(rawValue: k) {
                    loaded[action] = v
                }
            }
        } else {
            for action in SnapAction.allCases {
                loaded[action] = action.defaultCombo
            }
        }
        self.shortcuts = loaded
    }

    public func combo(for action: SnapAction) -> KeyCombo? {
        shortcuts[action]
    }

    public func setCombo(_ combo: KeyCombo?, for action: SnapAction) {
        if let combo {
            clearDuplicateShortcut(combo, excludingAction: action)
        }
        var copy = shortcuts
        if let combo {
            copy[action] = combo
        } else {
            copy.removeValue(forKey: action)
        }
        shortcuts = copy
    }

    public func resetShortcutsToDefault() {
        var defaultsMap: [SnapAction: KeyCombo] = [:]
        for action in SnapAction.allCases {
            defaultsMap[action] = action.defaultCombo
        }
        shortcuts = defaultsMap
    }

    // MARK: - Custom Layout CRUD

    public var activeCustomLayout: CustomLayoutTemplate? {
        if let id = activeCustomLayoutID, let found = customLayouts.first(where: { $0.id == id }) {
            return found
        }
        return customLayouts.first
    }

    public func upsertCustomLayout(_ template: CustomLayoutTemplate) {
        var copy = customLayouts
        if let idx = copy.firstIndex(where: { $0.id == template.id }) {
            copy[idx] = template
        } else {
            copy.append(template)
        }
        customLayouts = copy
        if activeCustomLayoutID == nil {
            activeCustomLayoutID = template.id
        }
    }

    public func deleteCustomLayout(id: UUID) {
        guard customLayouts.count > 1 else { return }
        var copy = customLayouts
        copy.removeAll { $0.id == id }
        customLayouts = copy
        if activeCustomLayoutID == id {
            activeCustomLayoutID = copy.first?.id
        }
    }

    public func resetCustomLayoutsToBuiltIn() {
        let presets = CustomLayoutTemplate.builtInPresets()
        customLayouts = presets
        activeCustomLayoutID = presets.first?.id
    }

    public func setShortcut(_ combo: KeyCombo?, forCustomZoneID zoneID: UUID, inLayoutID layoutID: UUID) {
        if let combo {
            clearDuplicateShortcut(combo, excludingZoneID: zoneID)
        }
        var copy = customLayouts
        guard let lIdx = copy.firstIndex(where: { $0.id == layoutID }),
              let zIdx = copy[lIdx].zones.firstIndex(where: { $0.id == zoneID }) else { return }
        copy[lIdx].zones[zIdx].shortcut = combo
        customLayouts = copy
    }

    // MARK: - Workspace CRUD

    public func upsertWorkspace(_ preset: WorkspacePreset) {
        var copy = workspaces
        if let idx = copy.firstIndex(where: { $0.id == preset.id }) {
            copy[idx] = preset
        } else {
            copy.append(preset)
        }
        workspaces = copy
    }

    public func deleteWorkspace(id: UUID) {
        workspaces.removeAll { $0.id == id }
    }

    public func setShortcut(_ combo: KeyCombo?, forWorkspaceID workspaceID: UUID) {
        if let combo {
            clearDuplicateShortcut(combo, excludingWorkspaceID: workspaceID)
        }
        var copy = workspaces
        guard let idx = copy.firstIndex(where: { $0.id == workspaceID }) else { return }
        copy[idx].shortcut = combo
        workspaces = copy
    }

    private func clearDuplicateShortcut(
        _ combo: KeyCombo,
        excludingAction: SnapAction? = nil,
        excludingZoneID: UUID? = nil,
        excludingWorkspaceID: UUID? = nil
    ) {
        // Clear matching built-in shortcuts
        var sCopy = shortcuts
        var sChanged = false
        for (k, v) in sCopy where k != excludingAction && v == combo {
            sCopy.removeValue(forKey: k)
            sChanged = true
        }
        if sChanged { shortcuts = sCopy }

        // Clear matching custom zone shortcuts
        var lCopy = customLayouts
        var lChanged = false
        for li in lCopy.indices {
            for zi in lCopy[li].zones.indices {
                if lCopy[li].zones[zi].id != excludingZoneID && lCopy[li].zones[zi].shortcut == combo {
                    lCopy[li].zones[zi].shortcut = nil
                    lChanged = true
                }
            }
        }
        if lChanged { customLayouts = lCopy }

        // Clear matching workspace shortcuts
        var wCopy = workspaces
        var wChanged = false
        for wi in wCopy.indices {
            if wCopy[wi].id != excludingWorkspaceID && wCopy[wi].shortcut == combo {
                wCopy[wi].shortcut = nil
                wChanged = true
            }
        }
        if wChanged { workspaces = wCopy }
    }

    public func isExcluded(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return false }
        return excludedApps.contains { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame }
    }

    public func addExcludedApp(bundleIdentifier: String, displayName: String) {
        guard !bundleIdentifier.isEmpty, !isExcluded(bundleIdentifier: bundleIdentifier) else { return }
        var copy = excludedApps
        copy.append(ExcludedAppEntry(bundleIdentifier: bundleIdentifier, displayName: displayName))
        copy.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        excludedApps = copy
    }

    public func removeExcludedApp(bundleIdentifier: String) {
        excludedApps.removeAll { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame }
    }

    private func saveShortcuts() {
        var dict: [String: KeyCombo] = [:]
        for (k, v) in shortcuts {
            dict[k.rawValue] = v
        }
        if let data = try? JSONEncoder().encode(dict) {
            defaults.set(data, forKey: shortcutsKey)
        }
    }

    private func saveExcludedApps() {
        if let data = try? JSONEncoder().encode(excludedApps) {
            defaults.set(data, forKey: excludedAppsKey)
        }
    }

    private func saveCustomLayouts() {
        if let data = try? JSONEncoder().encode(customLayouts) {
            defaults.set(data, forKey: customLayoutsKey)
        }
    }

    private func saveWorkspaces() {
        if let data = try? JSONEncoder().encode(workspaces) {
            defaults.set(data, forKey: workspacesKey)
        }
    }
}
