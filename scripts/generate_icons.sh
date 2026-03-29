#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

APP_ICONS_DIR="$ROOT_DIR/AppIcons/Assets.xcassets/AppIcon.appiconset"
APP_SOURCE_PNG="$ROOT_DIR/icons/AppIcon~ios-marketing.png"
APP_ICONSET_DIR="$ROOT_DIR/Pictora/Assets.xcassets/AppIcon.appiconset"
MENU_ICONSET_DIR="$ROOT_DIR/Pictora/Assets.xcassets/MenuBarIcon.imageset"

require_file() {
  local path="$1"

  if [ ! -f "$path" ]; then
    echo "Missing required file: $path" >&2
    exit 1
  fi
}

render_with_swift() {
  local mode="$1"
  local size="$2"
  local appearance="$3"
  local output="$4"

  /usr/bin/env SOURCE_PATH="$APP_SOURCE_PNG" OUTPUT_PATH="$output" RENDER_MODE="$mode" RENDER_SIZE="$size" RENDER_APPEARANCE="$appearance" /usr/bin/swift - <<'SWIFT'
import AppKit
import CoreImage
import Foundation

let env = ProcessInfo.processInfo.environment
let sourcePath = env["SOURCE_PATH"]!
let outputPath = env["OUTPUT_PATH"]!
let mode = env["RENDER_MODE"]!
let appearance = env["RENDER_APPEARANCE"]!
let size = CGFloat(Double(env["RENDER_SIZE"]!)!)

guard let source = NSImage(contentsOfFile: sourcePath) else {
    fputs("Unable to load source image\n", stderr)
    exit(1)
}

guard let tiff = source.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff) else {
    fputs("Unable to decode source image\n", stderr)
    exit(1)
}

guard let ciImage = CIImage(bitmapImageRep: bitmap) else {
    fputs("Unable to create CI image\n", stderr)
    exit(1)
}

let pixelSize = Int(size.rounded())
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pixelSize,
    pixelsHigh: pixelSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Unable to allocate bitmap\n", stderr)
    exit(1)
}

rep.size = NSSize(width: size, height: size)
NSGraphicsContext.saveGraphicsState()
guard let graphicsContext = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Unable to create graphics context\n", stderr)
    exit(1)
}
NSGraphicsContext.current = graphicsContext
graphicsContext.imageInterpolation = .high

let outputRect = NSRect(x: 0, y: 0, width: size, height: size)

if mode == "app" {
    let radius = size * 0.218
    NSBezierPath(roundedRect: outputRect, xRadius: radius, yRadius: radius).addClip()
    source.draw(in: outputRect, from: .zero, operation: .copy, fraction: 1)
} else {
    guard let sourceData = bitmap.bitmapData else {
        fputs("Unable to access source pixels\n", stderr)
        exit(1)
    }

    let width = bitmap.pixelsWide
    let height = bitmap.pixelsHigh
    let bytesPerRow = bitmap.bytesPerRow
    let samplesPerPixel = bitmap.samplesPerPixel

    guard let maskRep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 1,
        hasAlpha: false,
        isPlanar: false,
        colorSpaceName: .deviceWhite,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let maskData = maskRep.bitmapData else {
        fputs("Unable to allocate mask bitmap\n", stderr)
        exit(1)
    }

    var minX = width
    var minY = height
    var maxX = -1
    var maxY = -1

    for y in 0..<height {
        for x in 0..<width {
            let offset = y * bytesPerRow + x * samplesPerPixel
            let r = CGFloat(sourceData[offset]) / 255
            let g = CGFloat(sourceData[offset + 1]) / 255
            let b = CGFloat(sourceData[offset + 2]) / 255

            let maxChannel = max(r, g, b)
            let minChannel = min(r, g, b)
            let brightness = maxChannel
            let saturation = maxChannel == 0 ? 0 : (maxChannel - minChannel) / maxChannel
            let isGlyph = brightness >= 0.96 && saturation <= 0.08
            let value: UInt8 = isGlyph ? 255 : 0
            maskData[y * maskRep.bytesPerRow + x] = value

            if isGlyph {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
    }

    guard maxX >= minX, maxY >= minY,
          let fullMaskImage = maskRep.cgImage,
          let croppedMaskImage = fullMaskImage.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) else {
        fputs("Unable to create menu icon mask\n", stderr)
        exit(1)
    }

    graphicsContext.cgContext.clear(outputRect)
    let inset = size * 0.06
    let glyphRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let color: NSColor = appearance == "dark" ? .white : .black
    graphicsContext.cgContext.saveGState()
    graphicsContext.cgContext.clip(to: glyphRect, mask: croppedMaskImage)
    graphicsContext.cgContext.setFillColor(color.cgColor)
    graphicsContext.cgContext.fill(glyphRect)
    graphicsContext.cgContext.restoreGState()
}

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Unable to encode output image\n", stderr)
    exit(1)
}

try png.write(to: URL(fileURLWithPath: outputPath))
SWIFT
}

render_app_source_sizes() {
  mkdir -p "$APP_ICONS_DIR"

  for size in 16 32 64 128 256 512 1024; do
    render_with_swift app "$size" none "$APP_ICONS_DIR/${size}.png"
  done
}

require_file "$APP_SOURCE_PNG"
render_app_source_sizes

echo "Generating app icons from $APP_SOURCE_PNG"
cp "$APP_ICONS_DIR/16.png" "$APP_ICONSET_DIR/icon_16x16.png"
cp "$APP_ICONS_DIR/32.png" "$APP_ICONSET_DIR/icon_16x16@2x.png"
cp "$APP_ICONS_DIR/32.png" "$APP_ICONSET_DIR/icon_32x32.png"
cp "$APP_ICONS_DIR/64.png" "$APP_ICONSET_DIR/icon_32x32@2x.png"
cp "$APP_ICONS_DIR/128.png" "$APP_ICONSET_DIR/icon_128x128.png"
cp "$APP_ICONS_DIR/256.png" "$APP_ICONSET_DIR/icon_128x128@2x.png"
cp "$APP_ICONS_DIR/256.png" "$APP_ICONSET_DIR/icon_256x256.png"
cp "$APP_ICONS_DIR/512.png" "$APP_ICONSET_DIR/icon_256x256@2x.png"
cp "$APP_ICONS_DIR/512.png" "$APP_ICONSET_DIR/icon_512x512.png"
cp "$APP_ICONS_DIR/1024.png" "$APP_ICONSET_DIR/icon_512x512@2x.png"

echo "Generating menu bar icons from $APP_SOURCE_PNG"
render_with_swift menu 20 light "$MENU_ICONSET_DIR/MenuBarIconDark.png"
render_with_swift menu 40 light "$MENU_ICONSET_DIR/MenuBarIconDark@2x.png"
render_with_swift menu 20 dark "$MENU_ICONSET_DIR/MenuBarIconLight.png"
render_with_swift menu 40 dark "$MENU_ICONSET_DIR/MenuBarIconLight@2x.png"
rm -f "$MENU_ICONSET_DIR/MenuBarIcon.png" "$MENU_ICONSET_DIR/MenuBarIcon@2x.png" "$MENU_ICONSET_DIR/MenuBarIcon.pdf"

echo "Icon generation complete."
