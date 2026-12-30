import Foundation
import Observation
import ServiceManagement
import SwiftUI
import VitalsCore

@Observable
@MainActor
public final class SettingsStore {
    private let defaults: UserDefaults

    /// Invoked whenever a preference affecting sampling cadence, collection scope, or menu bar display changes.
    public var onSamplingPreferencesChanged: (() -> Void)?
    public var onMenuBarDisplayChanged: (() -> Void)?

    public var refreshInterval: RefreshInterval {
        didSet {
            guard oldValue != refreshInterval else { return }
            defaults.set(refreshInterval.rawValue, forKey: Keys.refreshInterval)
            onSamplingPreferencesChanged?()
        }
    }

    public var adaptiveBackgroundRate: Bool {
        didSet {
            guard oldValue != adaptiveBackgroundRate else { return }
            defaults.set(adaptiveBackgroundRate, forKey: Keys.adaptiveBackgroundRate)
            onSamplingPreferencesChanged?()
        }
    }

    public var showDiskIO: Bool {
        didSet {
            guard oldValue != showDiskIO else { return }
            defaults.set(showDiskIO, forKey: Keys.showDiskIO)
            onSamplingPreferencesChanged?()
        }
    }

    public var menuBarStyle: MenuBarStyle {
        didSet {
            guard oldValue != menuBarStyle else { return }
            defaults.set(menuBarStyle.rawValue, forKey: Keys.menuBarStyle)
            onMenuBarDisplayChanged?()
        }
    }

    public var showCPUInMenuBar: Bool {
        didSet {
            guard oldValue != showCPUInMenuBar else { return }
            defaults.set(showCPUInMenuBar, forKey: Keys.showCPUInMenuBar)
            onMenuBarDisplayChanged?()
        }
    }

    public var showMemoryInMenuBar: Bool {
        didSet {
            guard oldValue != showMemoryInMenuBar else { return }
            defaults.set(showMemoryInMenuBar, forKey: Keys.showMemoryInMenuBar)
            onMenuBarDisplayChanged?()
        }
    }

    public var showStorageInMenuBar: Bool {
        didSet {
            guard oldValue != showStorageInMenuBar else { return }
            defaults.set(showStorageInMenuBar, forKey: Keys.showStorageInMenuBar)
            onMenuBarDisplayChanged?()
            onSamplingPreferencesChanged?()
        }
    }

    public var colorCodedMenuBar: Bool {
        didSet {
            guard oldValue != colorCodedMenuBar else { return }
            defaults.set(colorCodedMenuBar, forKey: Keys.colorCodedMenuBar)
            onMenuBarDisplayChanged?()
        }
    }

    public var appearance: AppAppearance {
        didSet {
            guard oldValue != appearance else { return }
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
        }
    }

    public private(set) var launchAtLoginStatus: SMAppService.Status = .notRegistered
    public var launchAtLoginNotice: String?

    public var launchAtLogin: Bool {
        launchAtLoginStatus == .enabled || launchAtLoginStatus == .requiresApproval
    }

    public var launchAtLoginRequiresApproval: Bool {
        launchAtLoginStatus == .requiresApproval
    }

    public var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    private enum Keys {
        static let refreshInterval = "vitals.refreshInterval"
        static let adaptiveBackgroundRate = "vitals.adaptiveBackgroundRate"
        static let showDiskIO = "vitals.showDiskIO"
        static let menuBarStyle = "vitals.menuBarStyle"
        static let showCPUInMenuBar = "vitals.showCPUInMenuBar"
        static let showMemoryInMenuBar = "vitals.showMemoryInMenuBar"
        static let showStorageInMenuBar = "vitals.showStorageInMenuBar"
        static let colorCodedMenuBar = "vitals.colorCodedMenuBar"
        static let appearance = "vitals.appearance"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let raw = defaults.object(forKey: Keys.refreshInterval) as? Int,
           let parsed = RefreshInterval(rawValue: raw) {
            self.refreshInterval = parsed
        } else {
            self.refreshInterval = .twoSeconds
        }

        if defaults.object(forKey: Keys.adaptiveBackgroundRate) != nil {
            self.adaptiveBackgroundRate = defaults.bool(forKey: Keys.adaptiveBackgroundRate)
        } else {
            self.adaptiveBackgroundRate = true
        }

        if defaults.object(forKey: Keys.showDiskIO) != nil {
            self.showDiskIO = defaults.bool(forKey: Keys.showDiskIO)
        } else {
            self.showDiskIO = true
        }

        if let rawStyle = defaults.string(forKey: Keys.menuBarStyle),
           let parsedStyle = MenuBarStyle(rawValue: rawStyle) {
            self.menuBarStyle = parsedStyle
        } else {
            self.menuBarStyle = .rings
        }

        if defaults.object(forKey: Keys.showCPUInMenuBar) != nil {
            self.showCPUInMenuBar = defaults.bool(forKey: Keys.showCPUInMenuBar)
        } else {
            self.showCPUInMenuBar = true
        }

        if defaults.object(forKey: Keys.showMemoryInMenuBar) != nil {
            self.showMemoryInMenuBar = defaults.bool(forKey: Keys.showMemoryInMenuBar)
        } else {
            self.showMemoryInMenuBar = true
        }

        if defaults.object(forKey: Keys.showStorageInMenuBar) != nil {
            self.showStorageInMenuBar = defaults.bool(forKey: Keys.showStorageInMenuBar)
        } else {
            self.showStorageInMenuBar = false
        }

        if defaults.object(forKey: Keys.colorCodedMenuBar) != nil {
            self.colorCodedMenuBar = defaults.bool(forKey: Keys.colorCodedMenuBar)
        } else {
            self.colorCodedMenuBar = true
        }

        if let rawApp = defaults.string(forKey: Keys.appearance),
           let parsedApp = AppAppearance(rawValue: rawApp) {
            self.appearance = parsedApp
        } else {
            self.appearance = .system
        }

        syncLaunchAtLoginStatus()
    }

    public func syncLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        self.launchAtLoginStatus = status
        switch status {
        case .requiresApproval:
            self.launchAtLoginNotice = "Waiting for approval in System Settings → Login Items."
        case .enabled, .notRegistered, .notFound:
            self.launchAtLoginNotice = nil
        @unknown default:
            self.launchAtLoginNotice = nil
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginNotice = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            syncLaunchAtLoginStatus()
        } catch {
            syncLaunchAtLoginStatus()
            launchAtLoginNotice = "Could not update Login Item: \(error.localizedDescription)"
        }
    }

    public func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
