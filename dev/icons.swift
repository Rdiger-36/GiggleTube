// Draws the app icons of every color into the asset catalog. Run it from the root of the repository: swift dev/icons.swift
import AppKit

/// The same colors as in `Accent`, led by the red of the app and followed by the standard blue of the server.
let colors = ["f2293a", "ff8a1f", "ffc53d", "34c759", "2ec4b6", "3d8bff", "8e6bff", "ff5fa2", "0a5fff"]
let catalog = "GiggleTube/Assets.xcassets"

/// Reads "rrggbb".
func color(_ hex: String) -> CGColor {
    let value = Int(hex, radix: 16)!
    return CGColor(srgbRed: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255, alpha: 1)
}

/// Draws a triangle with round corners.
func triangle(_ c: CGContext, _ points: [CGPoint], round: Double) {
    c.setFillColor(.white); c.setStrokeColor(.white); c.setLineWidth(round); c.setLineJoin(.round)
    c.addLines(between: points); c.closePath(); c.drawPath(using: .fillStroke)
}

/// Writes one icon set.
func write(_ name: String, draw: (CGContext) -> Void) throws {
    let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    draw(c)
    let folder = URL(filePath: "\(catalog)/\(name).appiconset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "icon.png"))
    let contents = #"{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#
    try Data(contents.utf8).write(to: folder.appending(path: "Contents.json"))
}

for hex in colors {
    // The red ring is the standard icon and carries its name.
    try write(hex == colors[0] ? "AppIcon" : "Ring-\(hex)") { c in
        let shades = [CGColor(srgbRed: 0.13, green: 0.13, blue: 0.16, alpha: 1), CGColor(srgbRed: 0.03, green: 0.03, blue: 0.05, alpha: 1)]
        c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: shades as CFArray, locations: nil)!, start: CGPoint(x: 0, y: 1024), end: .zero, options: [])
        c.setStrokeColor(color(hex)); c.setLineWidth(92)
        c.addPath(CGPath(roundedRect: CGRect(x: 232, y: 172, width: 560, height: 680), cornerWidth: 270, cornerHeight: 270, transform: nil)); c.strokePath()
        triangle(c, [CGPoint(x: 440, y: 392), CGPoint(x: 440, y: 632), CGPoint(x: 640, y: 512)], round: 40)
    }
    // The icon of the server: its color and a large white triangle.
    try write("Plain-\(hex)") { c in
        c.setFillColor(color(hex)); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        triangle(c, [CGPoint(x: 392, y: 344), CGPoint(x: 392, y: 680), CGPoint(x: 680, y: 512)], round: 144)
    }
}
