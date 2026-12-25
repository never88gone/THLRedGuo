import SwiftUI

public enum TVLiquidGlassVariant {
    case surface
    case elevated
    case capsule
    case overlay
    case accent
    case prominent
    case focused
}

public struct TVLiquidGlassSurface<S: InsettableShape>: View {
    public let shape: S
    public var variant: TVLiquidGlassVariant
    public var isFocused: Bool
    public var isSelected: Bool
    public var borderWidth: CGFloat?

    public init(
        shape: S,
        variant: TVLiquidGlassVariant = .surface,
        isFocused: Bool = false,
        isSelected: Bool = false,
        borderWidth: CGFloat? = nil
    ) {
        self.shape = shape
        self.variant = variant
        self.isFocused = isFocused
        self.isSelected = isSelected
        self.borderWidth = borderWidth
    }

    private var effectiveVariant: TVLiquidGlassVariant {
        if variant == .prominent || variant == .overlay {
            return variant
        }
        if isFocused {
            return isSelected ? .prominent : .focused
        }
        if isSelected {
            return .accent
        }
        return variant
    }

    private var fillColors: [Color] {
        switch effectiveVariant {
        case .surface:
            return [TVColors.glassSurfaceTop, TVColors.glassSurfaceBottom]
        case .elevated:
            return [TVColors.glassElevatedTop, TVColors.glassElevatedBottom]
        case .capsule:
            return [TVColors.glassCapsuleTop, TVColors.glassCapsuleBottom]
        case .overlay:
            return [TVColors.glassOverlayTop, TVColors.glassOverlayBottom]
        case .accent:
            return [TVColors.glassAccentTop, TVColors.glassAccentBottom]
        case .prominent:
            return [TVColors.glassProminentTop, TVColors.glassProminentBottom]
        case .focused:
            return [TVColors.glassFocusedTop, TVColors.glassFocusedBottom]
        }
    }

    private var rimColors: [Color] {
        if effectiveVariant == .overlay {
            return [
                TVColors.glassRimOverlayTop,
                TVColors.glassRimOverlayMid,
                TVColors.glassRimOverlayBottom
            ]
        }
        if effectiveVariant == .prominent {
            return [
                TVColors.pureWhite.opacity(isFocused ? 0.92 : 0.65),
                TVColors.glassRimAccentTop,
                TVColors.glassRimAccentBottom
            ]
        }
        if effectiveVariant == .accent {
            return [
                TVColors.glassRimAccentTop,
                TVColors.glassRimMid,
                TVColors.glassRimAccentBottom
            ]
        }
        if isFocused {
            return [
                TVTheme.focusedBorderColor,
                TVColors.glassRimTop,
                TVTheme.focusedBorderColor.opacity(0.75)
            ]
        }
        return [
            TVColors.glassRimTop,
            TVColors.glassRimMid,
            TVColors.glassRimBottom
        ]
    }

    private var glossColor: Color {
        switch effectiveVariant {
        case .overlay:
            return TVColors.glassGlossOverlay
        case .prominent:
            return TVColors.pureWhite.opacity(0.28)
        default:
            return TVColors.glassGloss
        }
    }

    private var strokeWidth: CGFloat {
        if let borderWidth {
            return borderWidth
        }
        if isFocused {
            return TVTheme.focusedBorderWidth
        }
        if isSelected || effectiveVariant == .accent || effectiveVariant == .prominent {
            return 1.15
        }
        return 0.85
    }

    public var body: some View {
        ZStack {
            if effectiveVariant == .overlay {
                shape
                    .fill(Material.ultraThin)
                    .environment(\.colorScheme, .dark)
            } else if effectiveVariant == .elevated {
                shape
                    .fill(Material.regular)
            } else {
                shape
                    .fill(Material.thin)
            }

            shape
                .fill(
                    LinearGradient(
                        colors: fillColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            GeometryReader { geo in
                let glossHeight = min(max(geo.size.height * 0.28, 4), 16)
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [glossColor, glossColor.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: glossHeight)
                    Spacer(minLength: 0)
                }
            }
            .clipShape(shape)
            .allowsHitTesting(false)

            shape
                .strokeBorder(
                    LinearGradient(
                        colors: rimColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: strokeWidth
                )
        }
    }
}

public struct TVLiquidGlassModifier: ViewModifier {
    public let variant: TVLiquidGlassVariant
    public let cornerRadius: CGFloat
    public let isCapsule: Bool
    public let isFocused: Bool
    public let isSelected: Bool
    public let showShadow: Bool

    public init(
        variant: TVLiquidGlassVariant = .surface,
        cornerRadius: CGFloat = 16,
        isCapsule: Bool = false,
        isFocused: Bool = false,
        isSelected: Bool = false,
        showShadow: Bool = true
    ) {
        self.variant = variant
        self.cornerRadius = cornerRadius
        self.isCapsule = isCapsule
        self.isFocused = isFocused
        self.isSelected = isSelected
        self.showShadow = showShadow
    }

    private var shadowColor: Color {
        if !showShadow {
            return TVColors.clear
        }
        if isFocused {
            return (isSelected || variant == .prominent) ? TVColors.glassGlowFocused : TVTheme.focusedShadowColor
        }
        if isSelected || variant == .prominent || variant == .accent {
            return TVColors.glassGlowAccent
        }
        return TVColors.glassShadow
    }

    private var shadowRadius: CGFloat {
        if !showShadow {
            return 0
        }
        if isFocused {
            return 16
        }
        if variant == .elevated || isSelected || variant == .prominent {
            return 14
        }
        return 10
    }

    private var shadowY: CGFloat {
        if !showShadow {
            return 0
        }
        return isFocused ? 6 : 4
    }

    public func body(content: Content) -> some View {
        Group {
            if isCapsule {
                content
                    .background(
                        TVLiquidGlassSurface(
                            shape: Capsule(),
                            variant: variant,
                            isFocused: isFocused,
                            isSelected: isSelected
                        )
                    )
                    .clipShape(Capsule())
            } else {
                let rect = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                content
                    .background(
                        TVLiquidGlassSurface(
                            shape: rect,
                            variant: variant,
                            isFocused: isFocused,
                            isSelected: isSelected
                        )
                    )
                    .clipShape(rect)
            }
        }
        .shadow(color: shadowColor, radius: shadowRadius, x: 0, y: shadowY)
    }
}

public extension View {
    func tvLiquidGlass(
        _ variant: TVLiquidGlassVariant = .surface,
        cornerRadius: CGFloat = 16,
        isFocused: Bool = false,
        isSelected: Bool = false,
        showShadow: Bool = true
    ) -> some View {
        modifier(
            TVLiquidGlassModifier(
                variant: variant,
                cornerRadius: cornerRadius,
                isCapsule: false,
                isFocused: isFocused,
                isSelected: isSelected,
                showShadow: showShadow
            )
        )
    }

    func tvLiquidGlassCapsule(
        _ variant: TVLiquidGlassVariant = .capsule,
        isFocused: Bool = false,
        isSelected: Bool = false,
        showShadow: Bool = true
    ) -> some View {
        modifier(
            TVLiquidGlassModifier(
                variant: variant,
                cornerRadius: 0,
                isCapsule: true,
                isFocused: isFocused,
                isSelected: isSelected,
                showShadow: showShadow
            )
        )
    }
}

public struct TVLiquidGlassAmbientBackdrop: View {
    public init() {}

    public var body: some View {
        GeometryReader { geo in
            let maxSide = max(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(
                    colors: [TVColors.glassAmbientBaseTop, TVColors.glassAmbientBaseBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [TVColors.glassAmbientPrimary, TVColors.glassAmbientPrimary.opacity(0)],
                    center: .center,
                    startRadius: 20,
                    endRadius: maxSide * 0.52
                )
                .frame(width: maxSide * 0.9, height: maxSide * 0.9)
                .position(x: geo.size.width * 0.14, y: geo.size.height * 0.12)

                RadialGradient(
                    colors: [TVColors.glassAmbientSecondary, TVColors.glassAmbientSecondary.opacity(0)],
                    center: .center,
                    startRadius: 20,
                    endRadius: maxSide * 0.54
                )
                .frame(width: maxSide * 0.95, height: maxSide * 0.95)
                .position(x: geo.size.width * 0.88, y: geo.size.height * 0.82)

                RadialGradient(
                    colors: [TVColors.glassAmbientHighlight, TVColors.glassAmbientHighlight.opacity(0)],
                    center: .center,
                    startRadius: 10,
                    endRadius: maxSide * 0.42
                )
                .frame(width: maxSide * 0.72, height: maxSide * 0.72)
                .position(x: geo.size.width * 0.52, y: geo.size.height * 0.24)
            }
        }
        .ignoresSafeArea()
    }
}
