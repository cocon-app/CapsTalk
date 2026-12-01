#!/usr/bin/env swift
import AppKit
import Foundation

let width = 1200
let height = 630

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width,
    pixelsHigh: height,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    exit(1)
}

guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsCtx
let ctx = nsCtx.cgContext

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Background gradient
let bgColors = [
    NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.07, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.02, green: 0.03, blue: 0.04, alpha: 1).cgColor
] as CFArray
if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 1]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 600, y: 630), end: CGPoint(x: 600, y: 0), options: [])
}

// Soft green radial aura
let greenGlow = NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.45, alpha: 0.17)
let auraColors = [greenGlow.cgColor, NSColor.clear.cgColor] as CFArray
if let radial = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: auraColors, locations: [0, 1]) {
    ctx.drawRadialGradient(
        radial,
        startCenter: CGPoint(x: 215, y: 345),
        startRadius: 20,
        endCenter: CGPoint(x: 215, y: 345),
        endRadius: 430,
        options: []
    )
}

// Subtle card
let cardRect = CGRect(x: 48, y: 48, width: CGFloat(width - 96), height: CGFloat(height - 96))
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 32, cornerHeight: 32, transform: nil)
ctx.addPath(cardPath)
ctx.setFillColor(NSColor(calibratedWhite: 1.0, alpha: 0.025).cgColor)
ctx.fillPath()
ctx.addPath(cardPath)
ctx.setStrokeColor(NSColor(calibratedWhite: 1.0, alpha: 0.10).cgColor)
ctx.setLineWidth(1.5)
ctx.strokePath()

// AppIcon on left
let iconPath = "/Users/rikito/.gemini/antigravity/scratch/CapsTalk/docs/icon-preview.png"
if let icon = NSImage(contentsOfFile: iconPath) {
    icon.draw(in: NSRect(x: 112, y: 245, width: 176, height: 176))
}

// Title
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 80, weight: .heavy),
    .foregroundColor: NSColor.white
]
NSString(string: "CapsTalk").draw(at: NSPoint(x: 328, y: 348), withAttributes: titleAttrs)

// Subtitle
let subAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 28, weight: .medium),
    .foregroundColor: NSColor(calibratedRed: 0.65, green: 0.70, blue: 0.77, alpha: 1)
]
NSString(string: "Caps Lock as a Walkie-Talkie for Vibe Coding").draw(at: NSPoint(x: 332, y: 292), withAttributes: subAttrs)

// Pill mockup (compact & snug)
let pillRect = CGRect(x: 332, y: 184, width: 326, height: 62)
let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 31, cornerHeight: 31, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 24, color: NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.45, alpha: 0.35).cgColor)
ctx.addPath(pillPath)
ctx.setFillColor(NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.06, alpha: 0.96).cgColor)
ctx.fillPath()
ctx.restoreGState()

ctx.addPath(pillPath)
ctx.setStrokeColor(NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.45, alpha: 0.65).cgColor)
ctx.setLineWidth(2)
ctx.strokePath()

// Breathing dot inside pill
let dotRect = CGRect(x: 360, y: 208, width: 14, height: 14)
ctx.setFillColor(NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.45, alpha: 1).cgColor)
ctx.fillEllipse(in: dotRect)

// Waveform bars inside pill
let barHeights: [CGFloat] = [14, 24, 34, 28, 20, 30, 16]
for (idx, bh) in barHeights.enumerated() {
    let bx = 390 + CGFloat(idx) * 10
    let by = 215 - bh / 2
    let barRect = CGRect(x: bx, y: by, width: 5, height: bh)
    let barPath = CGPath(roundedRect: barRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
    ctx.addPath(barPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.45, alpha: 1).cgColor)
    ctx.fillPath()
}

// Timer + hint inside pill
let timerAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedDigitSystemFont(ofSize: 21, weight: .semibold),
    .foregroundColor: NSColor.white
]
NSString(string: "0:08").draw(at: NSPoint(x: 472, y: 201), withAttributes: timerAttrs)

let hintAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 17, weight: .medium),
    .foregroundColor: NSColor(calibratedWhite: 1.0, alpha: 0.55)
]
NSString(string: "Shiftで編集").draw(at: NSPoint(x: 536, y: 203), withAttributes: hintAttrs)

// Bottom tags aligned with title
let tagAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 19, weight: .semibold),
    .foregroundColor: NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.45, alpha: 0.92)
]
NSString(string: "macOS 14+  ·  Offline WhisperKit  ·  Apple Notarized  ·  MIT Open Source").draw(at: NSPoint(x: 332, y: 102), withAttributes: tagAttrs)

NSGraphicsContext.restoreGraphicsState()

let outURL = URL(fileURLWithPath: "/Users/rikito/.gemini/antigravity/scratch/CapsTalk/docs/ogp.png")
if let png = rep.representation(using: .png, properties: [:]) {
    try png.write(to: outURL)
    print("Generated \(outURL.path)")
}
