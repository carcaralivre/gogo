import AppKit
import Combine
import os

/// Descobre os apps instalados, guarda quais estão marcados e observa as pastas
/// para detectar apps novos. App novo instalado direto em /Applications ou ~/Applications
/// entra marcado; os do sistema e os de subpastas (onde ficam desinstaladores e afins)
/// entram desmarcados. Na primeira execução nada vem marcado.
@MainActor
final class AppCatalog: ObservableObject {
    /// Campo novo aqui precisa ser opcional: se a leitura do arquivo antigo falhar, a seleção se perde.
    private struct State: Codable, Equatable {
        var known: [String] = []
        var unchecked: [String] = []
    }

    private(set) var apps: [InstalledApp] = []
    /// O arquivo de estado existia mas não pôde ser lido, e a seleção recomeçou vazia.
    private(set) var selectionWasReset = false
    /// Última ação em massa, para poder desfazer. Guarda só os apps que de fato mudaram.
    private(set) var lastBulkChange: BulkChange?
    /// Apps exibidos na seção "Marcados". Fica fixo enquanto o usuário clica, para a lista não
    /// andar sob o cursor; `freezeSections` atualiza nos momentos em que ela pode se reorganizar.
    private var checkedSection: Set<String> = []
    private var unchecked: Set<String> = []
    private var known: Set<String> = []
    private var iconCache: [String: NSImage] = [:]
    /// O que está gravado em disco, para não regravar sem mudança.
    private var savedState: State?
    private var watcher: FolderWatcher?
    private var pendingRescan: DispatchWorkItem?
    private let log = Logger(subsystem: "com.eduardo.GoGo", category: "catalog")
    private let fm = FileManager.default

    /// Chamado sempre que a lista ou o estado de marcação muda.
    var onChange: (() -> Void)?

    private let roots: [(URL, AppSource)]
    private let stateURL: URL

    /// Os parâmetros existem para os testes; o app usa os padrões.
    init(roots: [(URL, AppSource)]? = nil, stateURL: URL? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.roots = roots ?? [
            (URL(fileURLWithPath: "/Applications", isDirectory: true), .local),
            (home.appendingPathComponent("Applications", isDirectory: true), .user),
            (URL(fileURLWithPath: "/System/Applications", isDirectory: true), .system),
        ]
        self.stateURL = stateURL ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GoGo", isDirectory: true)
            .appendingPathComponent("state.json")
        loadState()
    }

    func start() {
        for (url, source) in roots where source == .user && !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
        rescan()
        let watched = roots.filter { $0.1 != .system }.map(\.0)
        watcher = FolderWatcher(urls: watched, latency: 0.5) { [weak self] in self?.scheduleRescan() }
        if watcher == nil { log.error("Não foi possível observar as pastas de apps") }
    }

    // MARK: Marcação

    var checkedApps: [InstalledApp] { apps.filter { isChecked($0) } }

    func isChecked(_ app: InstalledApp) -> Bool { !unchecked.contains(app.id) }

    func setChecked(_ checked: Bool, id: String) {
        objectWillChange.send()
        if checked { unchecked.remove(id) } else { unchecked.insert(id) }
        selectionWasReset = false
        saveState()
        onChange?()
    }

    struct BulkChange {
        let ids: Set<String>
        let checked: Bool
    }

    /// Apps que uma ação em massa vai atingir. Com busca, só os resultados; sem busca, marcar
    /// deixa de fora os do sistema, senão um clique abriria coisas como o Assistente de Migração.
    func bulkTargets(checking: Bool, query: String) -> [InstalledApp] {
        apps.filter { $0.matches(query) && !(checking && query.isEmpty && $0.source == .system) }
    }

    /// Marca ou desmarca vários de uma vez. Retorna quantos mudaram.
    @discardableResult
    func setChecked(_ checked: Bool, all targets: [InstalledApp]) -> Int {
        let ids = Set(targets.filter { isChecked($0) != checked }.map(\.id))
        guard !ids.isEmpty else { return 0 }
        apply(checked, to: ids)
        lastBulkChange = BulkChange(ids: ids, checked: checked)
        return ids.count
    }

    func undoBulkChange() {
        guard let change = lastBulkChange else { return }
        apply(!change.checked, to: change.ids)
        lastBulkChange = nil
    }

    private func apply(_ checked: Bool, to ids: Set<String>) {
        objectWillChange.send()
        if checked { unchecked.subtract(ids) } else { unchecked.formUnion(ids) }
        selectionWasReset = false
        freezeSections()
        saveState()
        onChange?()
    }

    // MARK: Seções do painel

    func freezeSections() {
        objectWillChange.send()
        checkedSection = Set(checkedApps.map(\.id))
    }

    func sections(matching query: String) -> (checked: [InstalledApp], others: [InstalledApp]) {
        let visible = apps.filter { $0.matches(query) }
        return (visible.filter { checkedSection.contains($0.id) },
                visible.filter { !checkedSection.contains($0.id) })
    }

    // MARK: Ícones

    func icon(for app: InstalledApp) -> NSImage {
        if let cached = iconCache[app.id] { return cached }
        let image = NSWorkspace.shared.icon(forFile: app.url.path)
        image.size = NSSize(width: 16, height: 16)
        iconCache[app.id] = image
        return image
    }

    // MARK: Scan

    /// Reescaneia as pastas. Retorna os apps que apareceram desde o último scan.
    @discardableResult
    func rescan() -> [InstalledApp] {
        objectWillChange.send()
        var found: [String: InstalledApp] = [:]
        for (root, source) in roots {
            scan(directory: root, source: source, depth: 0, into: &found)
        }
        found.removeValue(forKey: Bundle.main.bundleIdentifier ?? "com.eduardo.GoGo")

        apps = disambiguated(Array(found.values))
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        let ids = Set(found.keys)
        let firstRun = known.isEmpty
        let newApps = ids.subtracting(known).compactMap { found[$0] }
        if firstRun {
            // Primeira execução: nada marcado, pra o primeiro clique não abrir dezenas de apps.
            unchecked = ids
        } else if !newApps.isEmpty {
            unchecked.formUnion(newApps.filter { !entersChecked($0) }.map(\.id))
            let names = newApps.map(\.name).joined(separator: ", ")
            log.notice("Novos apps detectados: \(names, privacy: .public)")
        }
        // Nunca esquece um app: durante uma atualização ele some por um instante e, se fosse
        // esquecido, voltaria como novo, perdendo a escolha do usuário.
        known.formUnion(ids)
        checkedSection.formUnion(newApps.filter { isChecked($0) }.map(\.id))
        iconCache = iconCache.filter { ids.contains($0.key) }
        saveState()
        onChange?()
        return newApps
    }

    private func entersChecked(_ app: InstalledApp) -> Bool {
        app.source != .system && !app.inSubfolder
    }

    /// Espera as mudanças pararem: durante a cópia de um app grande os eventos não cessam,
    /// e antes do fim o pacote ainda está incompleto.
    private func scheduleRescan() {
        pendingRescan?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.rescan() }
        pendingRescan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private static let maxDepth = 2

    private func scan(directory: URL, source: AppSource, depth: Int, into found: inout [String: InstalledApp]) {
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        // Só o ponto inicial conta como oculto: o macOS marca o link /Applications/Safari.app
        // com a flag "hidden", mas ele aparece normalmente no Finder.
        let items = names.filter { !$0.hasPrefix(".") }.sorted().map { directory.appendingPathComponent($0) }

        // Apps antes das subpastas: entre cópias com o mesmo bundle ID, fica a mais próxima da raiz.
        for item in items where item.pathExtension == "app" {
            guard let app = makeApp(url: item, source: source, inSubfolder: depth > 0) else { continue }
            if found[app.id] == nil { found[app.id] = app }
        }
        guard depth < Self.maxDepth else { return }
        for item in items where item.pathExtension != "app" && isDirectory(item) {
            scan(directory: item, source: source, depth: depth + 1, into: &found)
        }
    }

    /// Segue links simbólicos, usados por gerenciadores como o Nix.
    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Apps distintos com o mesmo nome localizado (ex.: "Siri.app" e "Siri AI.app" ambos
    /// exibidos como "Siri") passam a usar o nome do arquivo; se ainda colidir, a pasta.
    private func disambiguated(_ list: [InstalledApp]) -> [InstalledApp] {
        let groups = Dictionary(grouping: list, by: \.name)
        return list.map { app in
            guard let group = groups[app.name], group.count > 1 else { return app }
            let fileName = app.url.deletingPathExtension().lastPathComponent
            let fileNames = Set(group.map { $0.url.deletingPathExtension().lastPathComponent })
            let name = fileNames.count == group.count
                ? fileName
                : "\(fileName) (\(app.url.deletingLastPathComponent().lastPathComponent))"
            return InstalledApp(id: app.id, name: name, url: app.url,
                                bundleIdentifier: app.bundleIdentifier, source: app.source,
                                inSubfolder: app.inSubfolder)
        }
    }

    private func makeApp(url: URL, source: AppSource, inSubfolder: Bool) -> InstalledApp? {
        guard let bundle = Bundle(url: url), bundle.executableURL != nil else { return nil }
        let bundleID = bundle.bundleIdentifier
        // O Safari fica em /Applications só como link para dentro de /System.
        let source = url.resolvingSymlinksInPath().path.hasPrefix("/System/") ? .system : source
        var name = fm.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return InstalledApp(id: bundleID ?? url.path, name: name, url: url,
                            bundleIdentifier: bundleID, source: source, inSubfolder: inSubfolder)
    }

    // MARK: Persistência

    private func loadState() {
        guard fm.fileExists(atPath: stateURL.path) else { return }
        do {
            let state = try JSONDecoder().decode(State.self, from: Data(contentsOf: stateURL))
            known = Set(state.known)
            unchecked = Set(state.unchecked)
            savedState = state
        } catch {
            log.error("Estado ilegível, a seleção recomeça vazia: \(error.localizedDescription, privacy: .public)")
            selectionWasReset = true
            backUpUnreadableState()
        }
    }

    /// Guarda o arquivo ilegível antes que o próximo `saveState` o sobrescreva.
    private func backUpUnreadableState() {
        let backup = stateURL.appendingPathExtension("bak")
        do {
            if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
            try fm.moveItem(at: stateURL, to: backup)
        } catch {
            log.error("Falha ao guardar o estado ilegível: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveState() {
        let state = State(known: known.sorted(), unchecked: unchecked.sorted())
        guard state != savedState else { return }
        do {
            try fm.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state).write(to: stateURL, options: .atomic)
            savedState = state
        } catch {
            log.error("Falha ao salvar estado: \(error.localizedDescription, privacy: .public)")
        }
    }
}
