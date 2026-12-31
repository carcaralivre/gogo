import AppKit
import Testing
@testable import GoGo

@MainActor
struct StatusItemToolTipTests {
    private func shownText(mouseAt point: NSPoint) -> String {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 38, height: 38),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let button = NSButton(frame: NSRect(x: 8, y: 8, width: 22, height: 22))
        window.contentView?.addSubview(button)
        let toolTip = StatusItemToolTip("dica", on: button, mouseLocation: { point })
        return toolTip.view(button, stringForToolTip: 0, point: .zero, userData: nil)
    }

    @Test func apareceComOCursorNoIcone() {
        #expect(shownText(mouseAt: NSPoint(x: 119, y: 119)) == "dica")
    }

    @Test func apareceComOCursorNoTopoDaTela() {
        #expect(shownText(mouseAt: NSPoint(x: 119, y: 138)) == "dica")
    }

    @Test func naoApareceDepoisQueOCursorSaiu() {
        #expect(shownText(mouseAt: NSPoint(x: 90, y: 20)).isEmpty)
        #expect(shownText(mouseAt: NSPoint(x: 150, y: 119)).isEmpty)
    }
}
