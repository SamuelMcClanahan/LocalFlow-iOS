import Foundation

/// The Apple Intelligence cleanup switch, in the shared App Group so the keyboard reads it too.
nonisolated struct AppleIntelligenceCleanupSettings {
    private enum Key {
        static let cleanup = "experiments.appleIntelligenceCleanup"
    }

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        self.defaults = defaults
    }

    /// Drops what the speaker took back (`AppleIntelligenceCleaner`). On unless turned off.
    var isEnabled: Bool {
        get { defaults?.object(forKey: Key.cleanup) as? Bool ?? true }
        nonmutating set { defaults?.set(newValue, forKey: Key.cleanup) }
    }
}
