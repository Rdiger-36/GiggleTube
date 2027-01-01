// Draws the layered icon and the top shelf pictures of the Apple TV app. Run it from the root of the repository: swift dev/tv-icons.swift
import AppKit

let root = URL(filePath: "GiggleTubeTV/Assets.xcassets/App Icon & Top Shelf Image.brandassets")
let info = #""info":{"author":"xcode","version":1}"#

/// Writes a text file and creates its folder.
func write(_ text: String, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

/// Draws one picture. The ground is dark, the sign is the red ring with the play symbol.
func picture(width: Int, height: Int, ground: Bool, sign: Bool, to url: URL) throws {
    let alpha = ground ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)!
    if ground {
        let shades = [CGColor(srgbRed: 0.16, green: 0.16, blue: 0.2, alpha: 1), CGColor(srgbRed: 0.03, green: 0.03, blue: 0.05, alpha: 1)]
        c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: shades as CFArray, locations: nil)!, start: CGPoint(x: 0, y: height), end: .zero, options: [])
    }
    if sign {
        c.translateBy(x: Double(width) / 2, y: Double(height) / 2)
        c.scaleBy(x: Double(height) / 1024, y: Double(height) / 1024)
        c.setStrokeColor(CGColor(srgbRed: 0.949, green: 0.161, blue: 0.227, alpha: 1)); c.setLineWidth(92)
        c.addPath(CGPath(roundedRect: CGRect(x: -280, y: -340, width: 560, height: 680), cornerWidth: 270, cornerHeight: 270, transform: nil)); c.strokePath()
        c.setFillColor(.white); c.setStrokeColor(.white); c.setLineWidth(40); c.setLineJoin(.round)
        c.addLines(between: [CGPoint(x: -72, y: -120), CGPoint(x: -72, y: 120), CGPoint(x: 128, y: 0)]); c.closePath(); c.drawPath(using: .fillStroke)
    }
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
}

/// Writes a picture in the sizes the system asks for.
func imageSet(_ folder: URL, width: Int, height: Int, scales: [Int], ground: Bool, sign: Bool) throws {
    let entries = scales.map { #"{"filename":"\#($0)x.png","idiom":"tv","scale":"\#($0)x"}"# }.joined(separator: ",")
    try write("{\"images\":[\(entries)],\(info)}", folder.appending(path: "Contents.json"))
    for scale in scales { try picture(width: width * scale, height: height * scale, ground: ground, sign: sign, to: folder.appending(path: "\(scale)x.png")) }
}

/// Writes an icon whose sign floats above its ground.
func stack(_ name: String, width: Int, height: Int, scales: [Int]) throws {
    let folder = root.appending(path: name + ".imagestack")
    try write(#"{"layers":[{"filename":"Front.imagestacklayer"},{"filename":"Back.imagestacklayer"}],"# + info + "}", folder.appending(path: "Contents.json"))
    for (layer, ground) in [("Front", false), ("Back", true)] {
        let part = folder.appending(path: layer + ".imagestacklayer")
        try write("{\(info)}", part.appending(path: "Contents.json"))
        try imageSet(part.appending(path: "Content.imageset"), width: width, height: height, scales: scales, ground: ground, sign: !ground)
    }
}

try write("{\(info)}", root.deletingLastPathComponent().appending(path: "Contents.json"))
try write(#"{"assets":[{"filename":"App Icon - App Store.imagestack","idiom":"tv","role":"primary-app-icon","size":"1280x768"},{"filename":"App Icon.imagestack","idiom":"tv","role":"primary-app-icon","size":"400x240"},{"filename":"Top Shelf Image Wide.imageset","idiom":"tv","role":"top-shelf-image-wide","size":"2320x720"},{"filename":"Top Shelf Image.imageset","idiom":"tv","role":"top-shelf-image","size":"1920x720"}],"# + info + "}", root.appending(path: "Contents.json"))
try stack("App Icon", width: 400, height: 240, scales: [1, 2])
try stack("App Icon - App Store", width: 1280, height: 768, scales: [1])
try imageSet(root.appending(path: "Top Shelf Image.imageset"), width: 1920, height: 720, scales: [1, 2], ground: true, sign: true)
try imageSet(root.appending(path: "Top Shelf Image Wide.imageset"), width: 2320, height: 720, scales: [1, 2], ground: true, sign: true)
