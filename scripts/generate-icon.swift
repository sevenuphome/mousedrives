import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = root.appendingPathComponent("assets/MouseDrivesIcon.png")
let buildDir = root.appendingPathComponent("dist/icon-build", isDirectory: true)
let iconset = buildDir.appendingPathComponent("MouseDrives.iconset", isDirectory: true)
let output = root.appendingPathComponent("dist/MouseDrives.icns")

guard let sourceImage = NSImage(contentsOf: source) else {
    throw NSError(domain: "MouseDrivesIcon", code: 1, userInfo: [
        NSLocalizedDescriptionKey: "Missing icon source: \(source.path)"
    ])
}

try? FileManager.default.removeItem(at: buildDir)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func resizedImage(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    NSGraphicsContext.current?.imageInterpolation = .high
    sourceImage.draw(
        in: NSRect(x: 0, y: 0, width: size, height: size),
        from: NSRect(origin: .zero, size: sourceImage.size),
        operation: .copy,
        fraction: 1
    )
    return image
}

func writePNG(_ image: NSImage, to url: URL) throws {
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          let data = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "MouseDrivesIcon", code: 2)
    }
    try data.write(to: url)
}

let specs: [(String, CGFloat)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, size) in specs {
    try writePNG(resizedImage(size: size), to: iconset.appendingPathComponent(filename))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try process.run()
process.waitUntilExit()

if process.terminationStatus != 0 {
    throw NSError(domain: "MouseDrivesIcon", code: Int(process.terminationStatus))
}
