import AppKit

/// Colour of settled and breaking snow. A flat tint keeps it visible on white windows.
enum SnowTint: String, Codable, CaseIterable, Identifiable {
    case white, ice, lavender, grey, mint
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ice: return "Ice blue"
        case .lavender: return "Lavender"
        case .grey: return "Cool grey"
        case .mint: return "Frosty mint"
        case .white: return "White"
        }
    }
    /// The full colour, 0…1. The snow itself only gets a third of it.
    var deep: SIMD3<Float> {
        switch self {
        case .ice, .white: return SIMD3(118, 164, 222) / 255
        case .lavender: return SIMD3(150, 140, 214) / 255
        case .grey: return SIMD3(128, 142, 160) / 255
        case .mint: return SIMD3(104, 180, 178) / 255
        }
    }
    static let plain = SIMD3<Float>(249, 251, 255) / 255
    var fill: SIMD3<Float> { self == .white ? Self.plain : Self.plain + (deep - Self.plain) * 0.32 }
}

/// How a falling flake is drawn. The first two are flat and made of pixels, the others soft and round.
enum FlakeLook: String, Codable, CaseIterable, Identifiable {
    case powder, crystals, round, outlined, shadow      // the order the shader knows them in
    var id: String { rawValue }
    var title: String {
        switch self {
        case .powder: return "Powder"
        case .crystals: return "Specks and crystals"
        case .round: return "Round"
        case .outlined: return "Round, outlined"
        case .shadow: return "Round, shadow"
        }
    }
    var number: Float { Float(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// What sets settled snow apart from a white window.
enum SnowEdge: String, Codable, CaseIterable, Identifiable {
    case halo, shadow, outline, both, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .halo: return "Soft halo"
        case .shadow: return "Shadow"
        case .outline: return "Outline"
        case .both: return "Shadow and outline"
        case .none: return "Nothing"
        }
    }
}

extension SIMD3 where Scalar == Float {
    func cgColor(_ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(x), green: CGFloat(y), blue: CGFloat(z), alpha: alpha) }
}
