import AppKit

/// Retrato dos apps abertos num instante. Usado tanto para abrir quanto para exibir,
/// para o painel e o clique nunca discordarem.
struct RunningApps {
    private let bundleIDs: Set<String>
    private let paths: Set<String>

    init(_ running: [NSRunningApplication] = NSWorkspace.shared.runningApplications) {
        self.init(bundleIDs: Set(running.compactMap(\.bundleIdentifier)),
                  paths: Set(running.compactMap { $0.bundleURL?.standardizedFileURL.path }))
    }

    init(bundleIDs: Set<String>, paths: Set<String> = []) {
        self.bundleIDs = bundleIDs
        self.paths = paths
    }

    func contains(_ app: InstalledApp) -> Bool {
        if let bundleID = app.bundleIdentifier { return bundleIDs.contains(bundleID) }
        return paths.contains(app.url.standardizedFileURL.path)
    }
}
