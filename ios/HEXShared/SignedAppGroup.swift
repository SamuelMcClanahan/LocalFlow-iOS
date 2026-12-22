import Foundation

/// The App Group this copy of LocalFlow was signed for.
///
/// Tools that sign the app again for a personal Apple account (SideStore, iloader) add the team
/// ID to the bundle IDs and the App Group, but leave Info.plist's own `LocalFlowAppGroup` as it
/// was. The app and the keyboard can only share the group they were really given, and the
/// provisioning profile inside each of them says which that is.
nonisolated enum SignedAppGroup {
    static func current(configured: String, bundle: Bundle = .main) -> String {
        guard let profile = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: profile)
        else { return configured }
        return pick(configured: configured, granted: groups(inProfile: data)) {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }

    /// The app and the keyboard each work this out alone, so the order never depends on the
    /// profile's: LocalFlow's own group, then that group with something added, then any other.
    static func pick(configured: String, granted: [String], opens: (String) -> Bool) -> String {
        func rank(_ group: String) -> Int {
            group == configured ? 0 : group.hasPrefix(configured + ".") ? 1 : 2
        }
        return granted
            .sorted { (rank($0), $0) < (rank($1), $1) }
            .first(where: opens) ?? configured
    }

    /// A profile is a signed message with its property list in plain text inside.
    static func groups(inProfile data: Data) -> [String] {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound], format: nil
              ) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }
}
