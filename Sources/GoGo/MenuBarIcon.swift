import AppKit

/// Ícone ">>" (fast-forward) desenhado em código, como template para seguir dark/light.
enum MenuBarIcon {
    static func make() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.set()
            // O desenho vai de 1,7 a 17,3: meio ponto à direita do centro exato, porque as pontas
            // são leves e, centrado na régua, o ícone parece ter mais espaço à direita.
            for x in [CGFloat(2.5), CGFloat(9.5)] {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: 4.5))
                path.line(to: NSPoint(x: x + 7, y: 9))
                path.line(to: NSPoint(x: x, y: 13.5))
                path.close()
                path.lineJoinStyle = .round
                path.lineWidth = 1.6
                path.fill()
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "GoGo"
        return image
    }
}
