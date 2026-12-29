import AppKit
import SwiftUI

/// Conteúdo do popover: busca, marcados, "outros" colapsados e ações.
struct LauncherView: View {
    @ObservedObject var catalog: AppCatalog
    @ObservedObject var ui: PopoverState
    var onLaunch: () -> Void
    var onClose: (_ restoringFocus: Bool) -> Void

    @State private var contentHeight: CGFloat = 200
    @State private var loginEnabled = LoginItem.isEnabled
    @FocusState private var searchFocused: Bool

    @State private var running = RunningApps()

    private var trimmedQuery: String { ui.trimmedQuery }
    private var isSearching: Bool { ui.isSearching }

    var body: some View {
        let (checked, others) = catalog.sections(matching: trimmedQuery)
        let highlighted = ui.highlighted(in: catalog)?.id
        VStack(spacing: 0) {
            searchBar
            Divider()
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id("top")
                VStack(alignment: .leading, spacing: 1) {
                    if catalog.selectionWasReset {
                        Text("Não foi possível ler sua seleção, e ela recomeçou vazia. O arquivo antigo foi guardado como state.json.bak.")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    }
                    sectionHeader("Marcados", count: checked.count)
                    if checked.isEmpty {
                        emptyHint(checkedHint)
                    }
                    ForEach(checked) { row(for: $0, highlighted: $0.id == highlighted) }

                    othersHeader(count: others.count)
                        .id("othersHeader")
                    if ui.showOthers || isSearching {
                        Group {
                            if others.isEmpty {
                                emptyHint(isSearching
                                          ? "Nenhum não marcado com esse nome."
                                          : "Todos os apps estão marcados.")
                            }
                            ForEach(others) { row(for: $0, highlighted: $0.id == highlighted) }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    contentHeight = height
                }
            }
            .frame(height: min(max(contentHeight, 60), 440))
            .onAppear { proxy.scrollTo("top", anchor: .top) }
            .onChange(of: ui.scrollToTopRequest) { _, _ in
                proxy.scrollTo("top", anchor: .top)
            }
            .onChange(of: ui.highlightedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
            .onChange(of: ui.othersToggles) { _, _ in
                let expanded = ui.showOthers
                // Expandir: cabeçalho "Não marcados" vai pro topo da área visível, com os itens abaixo.
                // Recolher: o cabeçalho fica visível na base, em vez da lista dar um pulo seco.
                // Dois ciclos de runloop: garante que as linhas novas já tenham layout
                // antes de calcular o destino da rolagem (senão o alvo é cortado na altura antiga).
                DispatchQueue.main.async {
                    DispatchQueue.main.async {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo("othersHeader", anchor: expanded ? .top : .bottom)
                        }
                    }
                }
            }
            }
            if let notice = ui.notice {
                Divider()
                noticeBar(notice)
            }
            Divider()
            footer
        }
        .frame(width: 340)
        .onChange(of: trimmedQuery) { _, _ in catalog.freezeSections() }
        .onReceive(NSWorkspace.shared.publisher(for: \.runningApplications)) { running = RunningApps($0) }
        .onAppear {
            loginEnabled = LoginItem.isEnabled
            running = RunningApps()
            DispatchQueue.main.async { searchFocused = true }
        }
        .onExitCommand { onClose(true) }
    }

    // MARK: Partes

    private func row(for app: InstalledApp, highlighted: Bool) -> some View {
        let isChecked = catalog.isChecked(app)
        return AppRow(app: app, checked: isChecked, icon: catalog.icon(for: app), running: running.contains(app), highlighted: highlighted) {
            catalog.setChecked(!isChecked, id: app.id)
        }
    }

    private var checkedHint: String {
        if isSearching { return "Nenhum marcado com esse nome." }
        return catalog.checkedApps.isEmpty
            ? "Nenhum app marcado. Escolha abaixo os que o GoGo deve abrir."
            : "Os apps que você marcou aparecem aqui na próxima vez."
    }

    private func noticeBar(_ notice: PopoverState.Notice) -> some View {
        HStack {
            Text(notice.text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if notice.canUndo {
                Button("Desfazer") {
                    catalog.undoBulkChange()
                    ui.notice = nil
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func bulkButton(checking: Bool) -> some View {
        let targets = catalog.bulkTargets(checking: checking, query: trimmedQuery)
        let verb = checking ? "Marcar" : "Desmarcar"
        let scope = isSearching
            ? (targets.count == 1 ? "1 resultado" : "\(targets.count) resultados")
            : (checking ? "todos, menos os do macOS" : "todos")
        return Button("\(verb) \(scope)") {
            let count = catalog.setChecked(checking, all: targets)
            guard count > 0 else { return }
            let done = checking ? "marcado" : "desmarcado"
            ui.notice = .init(text: count == 1 ? "1 app \(done)." : "\(count) apps \(done)s.", canUndo: true)
        }
        .disabled(targets.isEmpty)
    }

    /// Conta o que o botão vai abrir de fato, não o total de marcados.
    private var launchLabel: String {
        let pending = Launcher.pending(from: catalog, running: running).count
        if pending == 0 { return catalog.checkedApps.isEmpty ? "Nenhum app marcado" : "Todos já abertos" }
        return pending == 1 ? "Abrir 1 app" : "Abrir \(pending) apps"
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Buscar app…", text: $ui.query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if !ui.query.isEmpty {
                Button { ui.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Limpar busca")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text("\(count)").font(.caption2.weight(.semibold))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Capsule().fill(Color.secondary.opacity(0.15)))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 3)
    }

    private func othersHeader(count: Int) -> some View {
        Button {
            guard !isSearching else { return }  // Na busca a seção fica sempre aberta.
            catalog.freezeSections()
            ui.setOthersExpanded(!ui.showOthers)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .rotationEffect(.degrees(ui.showOthers || isSearching ? 90 : 0))
                    .animation(.easeInOut(duration: 0.2), value: ui.showOthers)
                    .foregroundStyle(.secondary)
                Text("Não marcados").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("\(count)").font(.caption2.weight(.semibold))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(ui.showOthers || isSearching ? "expandido" : "recolhido")
        .padding(.horizontal, 6)
        .padding(.top, 12)
        .padding(.bottom, 3)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                onLaunch()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "forward.fill")
                    Text(launchLabel)
                    if ui.launchShortcutAvailable {
                        Text("⌃⌥⌘G").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .help(ui.launchShortcutAvailable ? "" : "O atalho ⌃⌥⌘G não está disponível: outro app já o usa.")
            .disabled(Launcher.pending(from: catalog, running: running).isEmpty)

            Spacer()

            Menu {
                bulkButton(checking: true)
                bulkButton(checking: false)
                Divider()
                Toggle("Iniciar com o macOS", isOn: Binding(
                    get: { loginEnabled },
                    set: { newValue in
                        ui.notice = LoginItem.setEnabled(newValue).map { .init(text: $0) }
                        loginEnabled = LoginItem.isEnabled
                    }
                ))
                Divider()
                Button("Sobre o GoGo") { showAbout() }
                Button("Sair do GoGo") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Opções")
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func showAbout() {
        onClose(false)
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSAttributedString(
            string: "Launcher de menu bar.\nClique: abre os apps marcados\nBotão direito: lista\n⌃⌥⌘G abre os apps, ⌃⌥⌘L mostra a lista",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
        )
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}

/// Linha de app: clicar em qualquer lugar alterna o check sem fechar o popover.
private struct AppRow: View {
    let app: InstalledApp
    let checked: Bool
    let icon: NSImage
    let running: Bool
    let highlighted: Bool
    let toggle: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                    .frame(width: 18)
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 18, height: 18)
                Text(app.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if running {
                    HStack(spacing: 4) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text("aberto").font(.caption2)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(highlighted ? Color.accentColor.opacity(0.22)
                      : hovering ? Color.primary.opacity(0.08) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(app.url.path)
        .accessibilityLabel(running ? "\(app.name), aberto" : app.name)
        .accessibilityValue(checked ? "marcado" : "desmarcado")
        .accessibilityAddTraits(.isToggle)
    }
}
