import AppKit
import Carbon
import SwiftUI

/// Estado de interface do popover compartilhado com a view.
@MainActor
final class PopoverState: ObservableObject {
    @Published var showOthers = false
    @Published var query = "" { didSet { highlightedID = nil } }
    /// Linha escolhida com as setas.
    @Published private(set) var highlightedID: String?
    @Published var launchShortcutAvailable = true
    /// Aviso exibido acima do rodapé até o painel fechar.
    @Published var notice: Notice?
    /// Muda quando o usuário expande ou recolhe "Não marcados", para a lista rolar até lá.
    @Published private(set) var othersToggles = 0

    struct Notice {
        let text: String
        var canUndo = false
    }
    @Published var scrollToTopRequest = 0

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }
    var isSearching: Bool { !trimmedQuery.isEmpty }

    /// Linhas na ordem em que aparecem na tela.
    func visibleApps(in catalog: AppCatalog) -> [InstalledApp] {
        let sections = catalog.sections(matching: trimmedQuery)
        return sections.checked + (showOthers || isSearching ? sections.others : [])
    }

    /// Alvo do Enter: a linha escolhida ou, durante a busca, o primeiro resultado.
    func highlighted(in catalog: AppCatalog) -> InstalledApp? {
        let visible = visibleApps(in: catalog)
        return visible.first { $0.id == highlightedID } ?? (isSearching ? visible.first : nil)
    }

    func moveHighlight(by offset: Int, in catalog: AppCatalog) {
        let visible = visibleApps(in: catalog)
        guard !visible.isEmpty else { return }
        let current = highlighted(in: catalog).flatMap { app in visible.firstIndex { $0.id == app.id } }
        let next = current.map { $0 + offset } ?? (offset > 0 ? 0 : visible.count - 1)
        highlightedID = visible[min(max(next, 0), visible.count - 1)].id
    }

    func toggleHighlighted(in catalog: AppCatalog) {
        guard let app = highlighted(in: catalog) else { return }
        catalog.setChecked(!catalog.isChecked(app), id: app.id)
    }

    /// Volta ao estado inicial: busca vazia, lista no topo e "Não marcados" recolhido,
    /// a não ser que não haja nada marcado: aí é lá que o usuário precisa começar.
    func resetForNextOpen(expandingOthers: Bool = false) {
        showOthers = expandingOthers
        query = ""
        notice = nil
    }

    /// Expandir é instantâneo (a rolagem animada até o cabeçalho é o feedback);
    /// recolher anima a saída das linhas. Animar a inserção quebrava a rolagem,
    /// porque o destino era calculado com o conteúdo ainda na altura antiga.
    func setOthersExpanded(_ expanded: Bool) {
        othersToggles += 1
        if expanded {
            showOthers = true
        } else {
            withAnimation(.easeInOut(duration: 0.25)) { showOthers = false }
        }
    }
}

/// Popover ancorado no item da barra. Fecha ao clicar fora ou com Esc.
@MainActor
final class LauncherPopover: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let state = PopoverState()
    private let catalog: AppCatalog
    private weak var statusItem: NSStatusItem?
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?

    init(catalog: AppCatalog, statusItem: NSStatusItem, onLaunch: @escaping () -> Void) {
        self.catalog = catalog
        self.statusItem = statusItem
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let view = LauncherView(catalog: catalog, ui: state, onLaunch: onLaunch, onClose: { [weak self] in self?.close(restoringFocus: $0) })
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
    }

    var isShown: Bool { popover.isShown }

    var launchShortcutAvailable: Bool {
        get { state.launchShortcutAvailable }
        set { state.launchShortcutAvailable = newValue }
    }

    private var closedAt = Date.distantPast
    var justClosed: Bool { Date().timeIntervalSince(closedAt) < 0.3 }

    func toggle() {
        if popover.isShown { close() } else { show() }
    }

    func show() {
        guard let button = statusItem?.button else { return }
        previousApp = Self.otherFrontmostApp
        NSApp.activate(ignoringOtherApps: true)
        state.resetForNextOpen(expandingOthers: catalog.checkedApps.isEmpty)
        catalog.freezeSections()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        button.highlight(true)
        DispatchQueue.main.async { [state] in state.scrollToTopRequest += 1 }
        // Qualquer clique fora do nosso app fecha o painel (o .transient nem sempre pega).
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.close() }
        }
        // O campo de busca tem o foco e consumiria as setas e o Enter.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) == true } ? nil : event
        }
    }

    /// Setas escolhem a linha e Enter alterna o check. Retorna se a tecla foi usada.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = popover.contentViewController?.view.window, event.window === window,
              event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        switch Int(event.keyCode) {
        case kVK_DownArrow: state.moveHighlight(by: 1, in: catalog)
        case kVK_UpArrow: state.moveHighlight(by: -1, in: catalog)
        case kVK_Return, kVK_ANSI_KeypadEnter: state.toggleHighlighted(in: catalog)
        default: return false
        }
        return true
    }

    func close(restoringFocus: Bool = true) {
        if !restoringFocus { previousApp = nil }
        popover.performClose(nil)
    }

    /// Entrega a quem vai mostrar uma janela a tarefa de devolver o foco depois.
    func takePreviousApp() -> NSRunningApplication? {
        defer { previousApp = nil }
        return previousApp ?? Self.otherFrontmostApp
    }

    private static var otherFrontmostApp: NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
    }

    func setOthersExpanded(_ expanded: Bool) {
        state.setOthersExpanded(expanded)
    }

    func setQuery(_ query: String) {
        state.query = query
    }

    func popoverWillClose(_ notification: Notification) {
        closedAt = Date()
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem?.button?.highlight(false)
        state.resetForNextOpen()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        // Devolve o foco pro app que estava ativo antes de abrir o painel. Se o GoGo já não está
        // ativo, o usuário clicou em outro app, e é lá que o foco deve ficar.
        if NSApp.isActive { previousApp?.activate() }
        previousApp = nil
    }
}
