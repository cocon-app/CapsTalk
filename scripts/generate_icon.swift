#!/usr/bin/env swift
import AppKit
import Foundation

func renderIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    guard let ctx = NSGraphicsContext.current?.cgContext else { return image }
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS icon outer padding (Apple HIG ~10% inset)
    let inset = size * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Outer subtle shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.02), blur: size * 0.04, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(cardPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.13, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()
    let bgColors = [
        NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.22, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 1).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: size / 2, y: cardRect.maxY),
            end: CGPoint(x: size / 2, y: cardRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle rim border
    ctx.addPath(cardPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
    ctx.setLineWidth(max(1.0, size * 0.008))
    ctx.strokePath()

    // Inner keycap bevel
    let keyInset = size * 0.17
    let keyRect = CGRect(x: keyInset, y: keyInset, width: size - keyInset * 2, height: size - keyInset * 2)
    let keyRadius = keyRect.width * 0.18
    let keyPath = CGPath(roundedRect: keyRect, cornerWidth: keyRadius, cornerHeight: keyRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(keyPath)
    ctx.clip()
    let keyColors = [
        NSColor(calibratedRed: 0.22, green: 0.24, blue: 0.28, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.16, alpha: 1).cgColor
    ] as CFArray
    if let keyGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: keyColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            keyGrad,
            start: CGPoint(x: size / 2, y: keyRect.maxY),
            end: CGPoint(x: size / 2, y: keyRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.addPath(keyPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.setLineWidth(max(1.0, size * 0.006))
    ctx.strokePath()

    // Glowing green Caps Lock LED (top-left of keycap)
    let ledSize = size * 0.085
    let ledOrigin = CGPoint(
        x: keyRect.minX + keyRect.width * 0.13,
        y: keyRect.maxY - keyRect.height * 0.13 - ledSize
    )
    let ledRect = CGRect(origin: ledOrigin, size: CGSize(width: ledSize, height: ledSize))
    let greenGlow = NSColor(calibratedRed: 0.22, green: 0.94, blue: 0.46, alpha: 1.0)

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: size * 0.06, color: greenGlow.withAlphaComponent(0.95).cgColor)
    ctx.setFillColor(greenGlow.cgColor)
    ctx.fillEllipse(in: ledRect)
    ctx.restoreGState()

    // Bright LED core highlight
    let coreRect = ledRect.insetBy(dx: ledSize * 0.24, dy: ledSize * 0.24)
    ctx.setFillColor(NSColor(calibratedRed: 0.78, green: 1.0, blue: 0.86, alpha: 0.9).cgColor)
    ctx.fillEllipse(in: coreRect)

    // Center mic SF Symbol
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: size * 0.30, weight: .semibold)
    if let mic = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) {
        let tinted = NSImage(size: mic.size)
        tinted.lockFocus()
        NSColor.white.withAlphaComponent(0.95).set()
        let r = NSRect(origin: .zero, size: mic.size)
        mic.draw(in: r)
        r.fill(using: .sourceAtop)
        tinted.unlockFocus()

        let drawRect = NSRect(
            x: (size - mic.size.width) / 2,
            y: (size - mic.size.height) / 2 - size * 0.02,
            width: mic.size.width,
            height: mic.size.height
        )
        tinted.draw(in: drawRect)
    }

    return image
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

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

for (filename, px) in specs {
    let img = renderIcon(size: px)
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        continue
    }
    try png.write(to: iconsetURL.appendingPathComponent(filename))
}
print("Generated iconset at \(iconsetURL.path)")
