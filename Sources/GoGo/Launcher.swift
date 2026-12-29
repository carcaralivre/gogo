import AppKit
import os

@MainActor
enum Launcher {
    nonisolated private static let log = Logger(subsystem: "com.eduardo.GoGo", category: "launcher")

    /// Apps marcados que ainda não estão rodando.
    static func pending(from catalog: AppCatalog, running: RunningApps = RunningApps()) -> [InstalledApp] {
        catalog.checkedApps.filter { !running.contains($0) }
    }

    /// Abre os apps em paralelo e retorna os nomes dos que falharam.
    static func launch(_ apps: [InstalledApp]) async -> [String] {
        log.notice("Disparando \(apps.count) apps (via clique, atalho ou URL)")
        return await withTaskGroup(of: String?.self) { group in
            for app in apps {
                group.addTask {
                    do {
                        _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                        return nil
                    } catch {
                        log.error("Falha ao abrir \(app.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                        return app.name
                    }
                }
            }
            var failed: [String] = []
            for await name in group {
                if let name { failed.append(name) }
            }
            return failed.sorted()
        }
    }
}
