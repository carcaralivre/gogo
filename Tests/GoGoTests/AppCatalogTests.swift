import Foundation
import Testing
@testable import GoGo

/// Cada teste roda em pastas temporárias próprias, sem tocar nos apps nem no estado reais.
@MainActor
final class AppCatalogTests {
    private let fm = FileManager.default
    private let base: URL
    private var local: URL { base.appendingPathComponent("Applications", isDirectory: true) }
    private var user: URL { base.appendingPathComponent("UserApplications", isDirectory: true) }
    private var system: URL { base.appendingPathComponent("SystemApplications", isDirectory: true) }
    private var stateURL: URL { base.appendingPathComponent("state/state.json") }
    private var backupURL: URL { base.appendingPathComponent("state/state.json.bak") }

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("gogo-tests-\(UUID().uuidString)", isDirectory: true)
        try install("slack", in: local)
        try install("zoom", in: local)
        try install("mail", in: system)
        try fm.createDirectory(at: user, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    // MARK: Apoio

    private func bundleURL(_ id: String, in folder: URL) -> URL {
        folder.appendingPathComponent("\(id).app", isDirectory: true)
    }

    private func install(_ id: String, in folder: URL) throws {
        let contents = bundleURL(id, in: folder).appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleExecutable": id, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        _ = fm.createFile(atPath: macOS.appendingPathComponent(id).path, contents: Data(),
                          attributes: [.posixPermissions: 0o755])
    }

    /// Executa `body` com o app fora da pasta, como acontece no meio de uma atualização.
    private func whileMissing(_ id: String, in folder: URL, _ body: () -> Void) throws {
        let away = base.appendingPathComponent("\(id)-fora", isDirectory: true)
        try fm.moveItem(at: bundleURL(id, in: folder), to: away)
        body()
        try fm.moveItem(at: away, to: bundleURL(id, in: folder))
    }

    private func openCatalog() -> AppCatalog {
        let catalog = AppCatalog(roots: [(local, .local), (user, .user), (system, .system)], stateURL: stateURL)
        catalog.rescan()
        return catalog
    }

    private func checked(_ catalog: AppCatalog) -> Set<String> { Set(catalog.checkedApps.map(\.id)) }

    // MARK: Primeira execução e persistência

    @Test func primeiraExecucaoComecaSemNadaMarcado() {
        let catalog = openCatalog()
        #expect(Set(catalog.apps.map(\.id)) == ["slack", "zoom", "mail"])
        #expect(checked(catalog).isEmpty)
        #expect(!catalog.selectionWasReset)
    }

    @Test func selecaoSobreviveAoReinicio() {
        openCatalog().setChecked(true, id: "slack")
        #expect(checked(openCatalog()) == ["slack"])
    }

    @Test func leArquivoDaVersao100() throws {
        try fm.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"known":["mail","slack","zoom"],"unchecked":["mail","zoom"]}"#.utf8).write(to: stateURL)
        #expect(checked(openCatalog()) == ["slack"])
    }

    // MARK: Apps que somem e voltam

    @Test func appDesmarcadoContinuaDesmarcadoDepoisDeAtualizar() throws {
        let catalog = openCatalog()
        catalog.setChecked(true, id: "slack")
        try whileMissing("zoom", in: local) {
            catalog.rescan()
            #expect(!catalog.apps.contains { $0.id == "zoom" })
        }
        catalog.rescan()
        #expect(catalog.apps.contains { $0.id == "zoom" })
        #expect(checked(catalog) == ["slack"])
    }

    @Test func appMarcadoContinuaMarcadoDepoisDeAtualizar() throws {
        let catalog = openCatalog()
        catalog.setChecked(true, id: "slack")
        try whileMissing("slack", in: local) { catalog.rescan() }
        catalog.rescan()
        #expect(checked(catalog) == ["slack"])
    }

    @Test func escolhaSobreviveAoReinicioComAppAusente() throws {
        openCatalog().setChecked(true, id: "slack")
        try whileMissing("zoom", in: local) { _ = openCatalog() }
        #expect(checked(openCatalog()) == ["slack"])
    }

    @Test func acoesEmMassaNaoMexemEmAppAusente() throws {
        let catalog = openCatalog()
        catalog.setChecked(true, id: "slack")
        try whileMissing("zoom", in: local) {
            catalog.rescan()
            catalog.setChecked(true, all: catalog.apps)
        }
        catalog.rescan()
        #expect(checked(catalog) == ["slack", "mail"])

        try whileMissing("slack", in: local) {
            catalog.rescan()
            catalog.setChecked(false, all: catalog.apps)
        }
        catalog.rescan()
        #expect(checked(catalog) == ["slack"])
    }

    // MARK: Ações em massa

    @Test func marcarTodosDeixaOSistemaDeForaEComBuscaSoPegaResultados() {
        let catalog = openCatalog()
        #expect(Set(catalog.bulkTargets(checking: true, query: "").map(\.id)) == ["slack", "zoom"])
        #expect(catalog.bulkTargets(checking: false, query: "").count == 3)
        #expect(catalog.bulkTargets(checking: true, query: "SLA").map(\.id) == ["slack"])
        #expect(catalog.bulkTargets(checking: true, query: "mail").map(\.id) == ["mail"])
    }

    @Test func desfazerRestauraASelecaoAnterior() {
        let catalog = openCatalog()
        catalog.setChecked(true, id: "slack")
        #expect(catalog.setChecked(true, all: catalog.apps) == 2)
        catalog.undoBulkChange()
        #expect(checked(catalog) == ["slack"])

        #expect(catalog.setChecked(false, all: catalog.apps) == 1)
        catalog.undoBulkChange()
        #expect(checked(catalog) == ["slack"])
        #expect(checked(openCatalog()) == ["slack"])
    }

    // MARK: Seções do painel

    @Test func listaNaoAndaEnquantoOUsuarioClica() {
        let catalog = openCatalog()
        catalog.setChecked(true, id: "slack")
        catalog.setChecked(true, id: "zoom")
        catalog.freezeSections()
        catalog.setChecked(false, id: "slack")
        #expect(catalog.sections(matching: "").checked.map(\.id) == ["slack", "zoom"])
        catalog.freezeSections()
        #expect(catalog.sections(matching: "").checked.map(\.id) == ["zoom"])
    }

    // MARK: Abertura

    @Test func soAbreOsMarcadosQueNaoEstaoRodando() {
        let catalog = openCatalog()
        catalog.setChecked(true, id: "slack")
        catalog.setChecked(true, id: "zoom")
        let pending = Launcher.pending(from: catalog, running: RunningApps(bundleIDs: ["slack"]))
        #expect(pending.map(\.id) == ["zoom"])
    }

    // MARK: Apps novos

    @Test func appNovoNaRaizEntraMarcado() throws {
        let catalog = openCatalog()
        try install("figma", in: local)
        try install("notion", in: user)
        catalog.rescan()
        #expect(checked(catalog) == ["figma", "notion"])
    }

    @Test func appNovoDoSistemaOuDeSubpastaEntraDesmarcado() throws {
        let catalog = openCatalog()
        try install("games", in: system)
        try install("uninstall-suite", in: local.appendingPathComponent("Suite", isDirectory: true))
        catalog.rescan()
        #expect(catalog.apps.contains { $0.id == "games" })
        #expect(catalog.apps.contains { $0.id == "uninstall-suite" })
        #expect(checked(catalog).isEmpty)
    }

    // MARK: Arquivo ilegível

    @Test func estadoIlegivelEhGuardadoEAvisado() throws {
        openCatalog().setChecked(true, id: "slack")
        // Duas vezes: a segunda precisa substituir o .bak da primeira.
        for content in ["{corrompido 1", "{corrompido 2"] {
            try Data(content.utf8).write(to: stateURL)
            let catalog = openCatalog()
            #expect(catalog.selectionWasReset)
            #expect(checked(catalog).isEmpty)
            #expect(try String(contentsOf: backupURL, encoding: .utf8) == content)
        }

        let catalog = openCatalog()
        #expect(!catalog.selectionWasReset)
        #expect(checked(catalog).isEmpty)
    }

    @Test func avisoSomeQuandoOUsuarioEscolheDeNovo() throws {
        _ = openCatalog()
        try Data("{corrompido".utf8).write(to: stateURL)
        let catalog = openCatalog()
        #expect(catalog.selectionWasReset)
        catalog.setChecked(true, id: "slack")
        #expect(!catalog.selectionWasReset)
    }
}
