import AppKit
import Carbon
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: LauncherPopover!
    private var launchHotKey: HotKey?
    private var listHotKey: HotKey?
    private let catalog = AppCatalog()
    private var isReady = false
    private var lastURLLaunch = Date.distantPast
    /// Evita empilhar alertas se o atalho for apertado com um já aberto.
    private var isShowingAlert = false
    /// URLs que chegaram antes do fim da inicialização (ex.: `open gogo://launch` com o app fechado).
    private var pendingURLs: [URL] = []
    private let log = Logger(subsystem: "com.eduardo.GoGo", category: "app")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = MenuBarIcon.make()
            button.toolTip = "GoGo — clique: abre os apps marcados · botão direito: lista"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("GoGo: abrir apps marcados")
            // O VoiceOver não tem clique direito, então a lista precisa de uma ação própria.
            button.setAccessibilityCustomActions([
                NSAccessibilityCustomAction(name: "Mostrar lista de apps") { [weak self] in
                    self?.toggleList()
                    return true
                },
            ])
        }

        popover = LauncherPopover(catalog: catalog, statusItem: statusItem) { [weak self] in self?.launchAll() }

        catalog.start()

        let modifiers = controlKey | optionKey | cmdKey
        launchHotKey = HotKey(keyCode: kVK_ANSI_G, modifiers: modifiers) { [weak self] in self?.launchAll() }
        listHotKey = HotKey(keyCode: kVK_ANSI_L, modifiers: modifiers) { [weak self] in
            guard let self, !isShowingAlert else { return }
            toggleList()
        }
        popover.launchShortcutAvailable = launchHotKey?.isRegistered == true
        if launchHotKey?.isRegistered != true { log.error("Atalho ⌃⌥⌘G indisponível") }
        if listHotKey?.isRegistered != true { log.error("Atalho ⌃⌥⌘L indisponível") }

        let frame = statusItem.button?.window?.frame ?? .zero
        log.notice("GoGo pronto: \(self.catalog.apps.count) apps, item visível=\(self.statusItem.isVisible), frame=\(NSStringFromRect(frame), privacy: .public)")

        isReady = true
        let queued = pendingURLs
        pendingURLs = []
        if !queued.isEmpty { handle(urls: queued) }
    }

    /// Abrir o GoGo de novo pelo Finder ou Spotlight mostra a lista: é a saída para quem está
    /// com o ícone escondido pelo notch ou por uma barra de menus cheia.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if isReady, !popover.isShown, !isShowingAlert { toggleList() }
        return false
    }

    /// URL scheme: `gogo://launch` dispara o mesmo que o clique esquerdo; `gogo://menu` abre/fecha a lista.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard isReady else {
            pendingURLs += urls
            return
        }
        handle(urls: urls)
    }

    private func handle(urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "gogo" {
            switch url.host?.lowercased() {
            case "launch", "open", "go":
                launchFromURL()
            case "menu", "list":
                toggleList()
                if wantsOthers(url) { expandOthersSoon() }
                applyQuery(from: url)
            default:
                log.error("URL desconhecida: \(url.absoluteString, privacy: .public)")
            }
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isSecondary {
            // O próprio clique no ícone já fecha o painel (.transient); não reabrir em seguida.
            if !popover.justClosed { toggleList() }
        } else {
            launchAll()
        }
    }

    private func toggleList() {
        if !popover.isShown { catalog.rescan() }
        popover.toggle()
    }

    private func wantsOthers(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.contains { $0.name == "others" && $0.value != "0" } ?? false
    }

    private func expandOthersSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.popover.setOthersExpanded(true)
        }
    }

    private func applyQuery(from url: URL) {
        guard let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "q" })?.value, !q.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.popover.setQuery(q)
        }
    }

    /// Qualquer página ou app pode chamar gogo://launch; o intervalo impede que um laço
    /// fique reabrindo o que o usuário fecha.
    private func launchFromURL() {
        guard Date().timeIntervalSince(lastURLLaunch) > 5 else { return }
        lastURLLaunch = Date()
        launchAll()
    }

    private func launchAll() {
        guard !isShowingAlert else { return }
        // Nada marcado: abrir a lista é mais útil do que só piscar o ícone.
        guard !catalog.checkedApps.isEmpty else {
            if !popover.isShown { toggleList() }
            return
        }
        if popover.isShown { popover.close() }
        let pending = Launcher.pending(from: catalog)
        confirmLaunch(of: pending.count) { [self] in
            pulse()
            Task {
                let failed = await Launcher.launch(pending)
                if !failed.isEmpty { showFailure(of: failed) }
            }
        }
    }

    private func showFailure(of names: [String]) {
        guard !isShowingAlert else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = names.count == 1
            ? "Não foi possível abrir \(names[0])"
            : "Não foi possível abrir \(names.count) apps"
        let list = names.count == 1 ? "" : names.joined(separator: ", ") + ".\n\n"
        alert.informativeText = list + "O app pode ter sido removido ou bloqueado pelo macOS. Tente abri-lo pelo Finder para ver o motivo."
        show(alert)
    }

    /// Acima disso, abrir tudo provavelmente não era a intenção.
    private static let confirmationThreshold = 15
    private static let skipConfirmationKey = "skipLaunchConfirmation"

    private func confirmLaunch(of count: Int, then launch: @escaping () -> Void) {
        guard count > Self.confirmationThreshold,
              !UserDefaults.standard.bool(forKey: Self.skipConfirmationKey) else { return launch() }
        let alert = NSAlert()
        alert.messageText = "Abrir \(count) apps de uma vez?"
        alert.informativeText = "Eles estão marcados no GoGo e ainda não estão abertos."
        alert.addButton(withTitle: "Abrir \(count) apps")
        // O AppKit só associa Esc sozinho a um botão chamado "Cancel".
        alert.addButton(withTitle: "Cancelar").keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Não perguntar de novo"
        show(alert) { response in
            guard response == .alertFirstButtonReturn else { return }
            if alert.suppressionButton?.state == .on {
                UserDefaults.standard.set(true, forKey: Self.skipConfirmationKey)
            }
            launch()
        }
    }

    /// O alerta abre pelo run loop, e não direto daqui: quem chama pode estar num bloco da fila
    /// principal (atalho, Task), e ela ficaria parada enquanto o alerta estivesse aberto. Nessa
    /// situação o AppKit às vezes deixa de responder ao Esc.
    private func show(_ alert: NSAlert, then completion: @escaping (NSApplication.ModalResponse) -> Void = { _ in }) {
        isShowingAlert = true
        RunLoop.main.perform { [self] in
            MainActor.assumeIsolated {
                let previous = popover.takePreviousApp()
                NSApp.activate(ignoringOtherApps: true)
                let response = alert.runModal()
                isShowingAlert = false
                previous?.activate()
                completion(response)
            }
        }
    }

    /// Feedback visual rápido no ícone ao disparar.
    private func pulse() {
        guard let button = statusItem.button else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            button.animator().alphaValue = 0.2
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                button.animator().alphaValue = 1
            }
        }
    }
}
