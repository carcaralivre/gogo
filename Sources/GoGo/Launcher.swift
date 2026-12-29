import AppKit
import os

@MainActor
enum Launcher {
    nonisolated private static let log = Logger(subsystem: "com.eduardo.GoGo", category: "launcher")

    /// Apps marcados que ainda não estão rodando.
    static func pending(from catalog: AppCatalog, running: RunningApps = RunningApps()) -> [InstalledApp] {
        catalog.checkedApps.filter { !running.contains($0) }
    }

    static func launch(_ apps: [InstalledApp]) {
        for app in apps {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.openApplication(at: app.url, configuration: config) { _, error in
                if let error {
                    log.error("Falha ao abrir \(app.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        log.notice("Disparados \(apps.count) apps (via clique, atalho ou URL)")
    }
}
