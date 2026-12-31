import AppKit

/// Tooltip do ícone da barra que só aparece, e só permanece, com o cursor sobre o ícone.
///
/// O `toolTip` comum depende do evento "mouse saiu" para ser cancelado. Se ele não chega ao item
/// da barra, o tooltip abre atrasado onde o cursor estiver, longe do ícone, e fica preso na tela.
@MainActor
final class StatusItemToolTip: NSObject, NSViewToolTipOwner {
    private weak var button: NSView?
    private let text: String
    private let mouseLocation: () -> NSPoint
    private var exitTimer: Timer?

    init(_ text: String, on button: NSView, mouseLocation: @escaping () -> NSPoint = { NSEvent.mouseLocation }) {
        self.text = text
        self.button = button
        self.mouseLocation = mouseLocation
        super.init()
        install()
        // O `toolTip` comum também servia de ajuda para o VoiceOver.
        button.setAccessibilityHelp(text)
    }

    /// O AppKit pergunta o texto na hora de exibir; vazio, ele não mostra nada.
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        guard isMouseOverItem else { return "" }
        hideWhenMouseLeaves()
        return text
    }

    private var isMouseOverItem: Bool {
        guard let window = button?.window else { return false }
        // Diferente de `contains`, inclui a borda de cima, onde o cursor para no topo da tela.
        return NSMouseInRect(mouseLocation(), window.frame, false)
    }

    private func install() {
        guard let button else { return }
        button.addToolTip(button.bounds, owner: self, userData: nil)
    }

    private func hideWhenMouseLeaves() {
        exitTimer?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                guard !self.isMouseOverItem else { return }
                timer.invalidate()
                // Remover é o que fecha um tooltip aberto; reinstala para a próxima passada.
                self.button?.removeAllToolTips()
                self.install()
            }
        }
        exitTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}
