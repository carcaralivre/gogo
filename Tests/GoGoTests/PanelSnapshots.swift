import AppKit
import SwiftUI
import Testing
@testable import GoGo

/// Renderiza o painel em PNG para revisão visual. Só roda com GOGO_SNAPSHOTS=<pasta>,
/// como faz o CI; não compara imagens.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GOGO_SNAPSHOTS"] != nil), .serialized)
struct PanelSnapshots {
    private let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["GOGO_SNAPSHOTS"] ?? "/tmp")

    /// Usa os apps reais da máquina, com o estado numa pasta temporária.
    private func catalog(checking ids: [String]) -> AppCatalog {
        let state = FileManager.default.temporaryDirectory.appendingPathComponent("gogo-\(UUID().uuidString)/state.json")
        let catalog = AppCatalog(stateURL: state)
        catalog.rescan()
        let t = Date(); catalog.rescan(); print("VARREDURA \(catalog.apps.count) apps em \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        ids.forEach { catalog.setChecked(true, id: $0) }
        catalog.freezeSections()
        return catalog
    }

    private func render(_ name: String, _ catalog: AppCatalog, _ state: PopoverState) async throws {
        for (suffix, appearance) in [("claro", NSAppearance.Name.aqua), ("escuro", .darkAqua)] {
            let view = LauncherView(catalog: catalog, ui: state, onLaunch: {}, onClose: { _ in })
                .background(Color(nsColor: .windowBackgroundColor))
            let hosting = NSHostingController(rootView: view)
            hosting.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: hosting)
            window.appearance = NSAppearance(named: appearance)
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(900))
            let content = try #require(window.contentView)
            let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: rep)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try #require(rep.representation(using: .png, properties: [:]))
                .write(to: output.appendingPathComponent("\(name)-\(suffix).png"))
            window.close()
        }
    }

    private let common = ["com.apple.mail", "com.apple.Notes", "com.apple.finder", "com.apple.Terminal", "com.apple.iCal"]

    @Test func primeiroUso() async throws {
        let state = PopoverState()
        state.resetForNextOpen(expandingOthers: true)
        try await render("1-primeiro-uso", catalog(checking: []), state)
    }

    @Test func comMarcados() async throws {
        try await render("2-marcados", catalog(checking: common), PopoverState())
    }

    @Test func buscando() async throws {
        let state = PopoverState()
        state.query = "a"
        try await render("3-busca", catalog(checking: common), state)
    }

    @Test func avisoComDesfazer() async throws {
        let catalog = catalog(checking: common)
        let state = PopoverState()
        let count = catalog.setChecked(true, all: catalog.bulkTargets(checking: true, query: ""))
        state.notice = .init(text: "\(count) apps marcados.", canUndo: true)
        try await render("4-desfazer", catalog, state)
    }
}
