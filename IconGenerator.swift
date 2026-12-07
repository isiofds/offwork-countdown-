import AppKit

let canvas = NSSize(width: 1024, height: 1024)
let image = NSImage(size: canvas)
image.lockFocus()

// 深色圆角底
let bg = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 1024, height: 1024),
                      xRadius: 224, yRadius: 224)
NSColor(red: 0.10, green: 0.14, blue: 0.24, alpha: 1.0).setFill()
bg.fill()

// 时钟外圈
let center = NSPoint(x: 512, y: 545)
let clockRect = NSRect(x: center.x - 300, y: center.y - 300, width: 600, height: 600)
let clock = NSBezierPath(ovalIn: clockRect)
clock.lineWidth = 34
NSColor.white.withAlphaComponent(0.95).setStroke()
clock.stroke()

// 刻度
for i in 0..<12 {
    let angle = Double(i) * .pi / 6
    let outer = NSPoint(x: center.x + cos(angle) * 262, y: center.y + sin(angle) * 262)
    let inner = NSPoint(x: center.x + cos(angle) * 224, y: center.y + sin(angle) * 224)
    let tick = NSBezierPath()
    tick.move(to: inner)
    tick.line(to: outer)
    tick.lineWidth = i % 3 == 0 ? 18 : 10
    tick.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.8).setStroke()
    tick.stroke()
}

// 指针指向 18:00（时针朝下、分针朝上）
let hourHand = NSBezierPath()
hourHand.move(to: center)
hourHand.line(to: NSPoint(x: center.x, y: center.y - 170))
hourHand.lineWidth = 30
hourHand.lineCapStyle = .round
NSColor(red: 0.35, green: 0.85, blue: 0.62, alpha: 1.0).setStroke()
hourHand.stroke()

let minuteHand = NSBezierPath()
minuteHand.move(to: center)
minuteHand.line(to: NSPoint(x: center.x, y: center.y + 230))
minuteHand.lineWidth = 20
minuteHand.lineCapStyle = .round
NSColor.white.setStroke()
minuteHand.stroke()

let pin = NSBezierPath(ovalIn: NSRect(x: center.x - 22, y: center.y - 22, width: 44, height: 44))
NSColor.white.setFill()
pin.fill()

// 底部 “OFF WORK”
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.boldSystemFont(ofSize: 92),
    .foregroundColor: NSColor.white
]
let text = NSString(string: "OFF WORK")
let textSize = text.size(withAttributes: attrs)
text.draw(at: NSPoint(x: (1024 - textSize.width) / 2, y: 92), withAttributes: attrs)

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    exit(1)
}
try png.write(to: URL(fileURLWithPath: "/tmp/offwork_icon.png"))
print("图标已生成")
