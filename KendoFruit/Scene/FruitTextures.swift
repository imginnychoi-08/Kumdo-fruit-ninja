import CoreGraphics
import RealityKit
import UIKit
import os
import simd

/// Skins and cut faces drawn in code, so the app ships no image files.
@MainActor
enum FruitTextures {
    struct Pair {
        let skin: MaterialParameters.Texture
        let flesh: MaterialParameters.Texture
    }

    private static let logger = Logger(subsystem: "org.nvot.kendofruit", category: "FruitTextures")
    private static let size: CGFloat = 256
    private static var cache: [FruitKind: Pair] = [:]

    /// Nil if drawing fails; the caller then uses plain colours.
    static func textures(for kind: FruitKind) -> Pair? {
        if let cached = cache[kind] { return cached }
        do {
            let pair = Pair(skin: try texture { drawSkin(kind, in: $0) },
                            flesh: try texture { drawFlesh(kind, in: $0) })
            cache[kind] = pair
            return pair
        } catch {
            logger.error("Texture failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static func texture(_ draw: (CGContext) -> Void) throws -> MaterialParameters.Texture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
            .image { draw($0.cgContext) }
        guard let cgImage = image.cgImage else { throw CocoaError(.featureUnsupported) }
        let resource = try TextureResource(image: cgImage, options: .init(semantic: .color))
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .repeat
        sampler.minFilter = .linear
        sampler.magFilter = .linear
        return MaterialParameters.Texture(resource, sampler: .init(sampler))
    }

    private static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        UIColor(red: r, green: g, blue: b, alpha: 1).cgColor
    }

    // MARK: - Skin

    private static func drawSkin(_ kind: FruitKind, in context: CGContext) {
        context.setFillColor(DojoFactory.color(kind.skinColor).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        var rng = SeededRandom(seed: UInt64(kind.rawValue.count) &* 97)
        func dots(_ count: Int, radius: CGFloat, _ fill: CGColor) {
            context.setFillColor(fill)
            for _ in 0..<count {
                let x = CGFloat(rng.range(0, 1)) * size, y = CGFloat(rng.range(0, 1)) * size
                context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
        switch kind {
        case .watermelon:
            context.setFillColor(color(0.03, 0.2, 0.05))
            for stripe in 0..<8 { context.fill(CGRect(x: CGFloat(stripe) * 32, y: 0, width: 13, height: size)) }
        case .pineapple:
            context.setStrokeColor(color(0.42, 0.24, 0.02))
            context.setLineWidth(4)
            for line in stride(from: -size, through: size * 2, by: 32) {
                context.strokeLineSegments(between: [CGPoint(x: line, y: 0), CGPoint(x: line + size, y: size)])
                context.strokeLineSegments(between: [CGPoint(x: line, y: 0), CGPoint(x: line - size, y: size)])
            }
        case .strawberry: dots(160, radius: 3, color(1, 0.85, 0.3))
        case .mango: dots(40, radius: 22, UIColor(red: 0.9, green: 0.15, blue: 0.1, alpha: 0.16).cgColor)
        case .dragonfruit: dots(35, radius: 9, color(0.45, 0.7, 0.2))
        case .coconut, .kiwi: dots(700, radius: 1.5, color(0.65, 0.5, 0.28))
        case .apple, .orange, .lemon, .peach, .plum, .pear, .raspberry:
            dots(350, radius: 1.5, UIColor(white: 1, alpha: 0.3).cgColor)
        }
    }

    // MARK: - Cut face (the middle of the image is the middle of the cut, the rim is the skin)

    private static func drawFlesh(_ kind: FruitKind, in context: CGContext) {
        let centre = CGPoint(x: size / 2, y: size / 2)
        func disc(_ fraction: CGFloat, _ fill: CGColor) {
            let radius = size / 2 * fraction
            context.setFillColor(fill)
            context.fillEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius,
                                           width: radius * 2, height: radius * 2))
        }
        func ring(_ count: Int, at fraction: CGFloat, dot: CGSize, _ fill: CGColor) {
            context.setFillColor(fill)
            for i in 0..<count {
                context.saveGState()
                context.translateBy(x: centre.x, y: centre.y)
                context.rotate(by: CGFloat(i) / CGFloat(count) * 2 * .pi)
                context.fillEllipse(in: CGRect(x: size / 2 * fraction - dot.width / 2, y: -dot.height / 2,
                                               width: dot.width, height: dot.height))
                context.restoreGState()
            }
        }
        func spokes(_ count: Int, _ stroke: CGColor, width: CGFloat) {
            context.setStrokeColor(stroke)
            context.setLineWidth(width)
            for i in 0..<count {
                let angle = CGFloat(i) / CGFloat(count) * 2 * .pi
                context.strokeLineSegments(between: [centre, CGPoint(x: centre.x + cos(angle) * size * 0.43,
                                                                     y: centre.y + sin(angle) * size * 0.43)])
            }
        }
        // Skin round the edge, then the flesh.
        context.setFillColor(DojoFactory.color(kind.skinColor).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let flesh = DojoFactory.color(kind.fleshColor).cgColor
        let pale = color(1, 0.96, 0.85)
        let black = color(0.05, 0.03, 0.02)
        switch kind {
        case .watermelon:
            disc(0.93, color(0.85, 0.95, 0.75))
            disc(0.82, flesh)
            ring(11, at: 0.55, dot: CGSize(width: 15, height: 9), black)
            ring(6, at: 0.3, dot: CGSize(width: 13, height: 8), black)
        case .orange, .lemon:
            disc(0.92, pale)
            disc(0.84, flesh)
            spokes(10, pale, width: 5)
            disc(0.14, pale)
        case .kiwi:
            disc(0.92, flesh)
            spokes(28, color(0.8, 0.95, 0.5), width: 3)
            disc(0.3, pale)
            ring(24, at: 0.42, dot: CGSize(width: 9, height: 5), black)
        case .apple, .pear:
            disc(0.92, flesh)
            ring(5, at: 0.22, dot: CGSize(width: 38, height: 20), color(0.9, 0.82, 0.55))
            ring(5, at: 0.22, dot: CGSize(width: 15, height: 8), color(0.28, 0.13, 0.04))
        case .strawberry:
            disc(0.9, flesh)
            spokes(22, color(1, 0.75, 0.75), width: 4)
            disc(0.32, color(1, 0.88, 0.85))
        case .peach, .plum:
            disc(0.92, flesh)
            disc(0.4, color(0.85, 0.25, 0.15))
            disc(0.3, color(0.45, 0.22, 0.08))
        case .mango:
            disc(0.92, flesh)
            spokes(36, color(1, 0.84, 0.25), width: 3)
            context.setFillColor(color(0.98, 0.88, 0.5))
            context.fillEllipse(in: CGRect(x: size * 0.36, y: size * 0.25, width: size * 0.28, height: size * 0.5))
        case .pineapple:
            disc(0.9, flesh)
            spokes(24, color(1, 0.96, 0.6), width: 6)
            disc(0.24, color(0.95, 0.75, 0.2))
        case .dragonfruit:
            disc(0.86, flesh)
            var rng = SeededRandom(seed: 11)
            context.setFillColor(black)
            for _ in 0..<110 {
                let angle = CGFloat(rng.range(0, 6.283)), radius = CGFloat(rng.range(0, 1)).squareRoot() * size * 0.39
                context.fillEllipse(in: CGRect(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius,
                                               width: 5, height: 5))
            }
        case .raspberry:
            disc(0.9, flesh)
            ring(14, at: 0.68, dot: CGSize(width: 26, height: 22), color(0.85, 0.15, 0.32))
            disc(0.3, color(1, 0.82, 0.84))
        case .coconut:
            disc(0.9, flesh)
            disc(0.5, color(0.8, 0.88, 0.9))
        }
    }
}
