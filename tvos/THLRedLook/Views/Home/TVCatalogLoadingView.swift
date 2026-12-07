import SwiftUI

public struct TVCatalogLoadingView: View {
    public let categoryName: String

    public init(categoryName: String) {
        self.categoryName = categoryName
    }

    public var body: some View {
        VStack(spacing: 16) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate * 6.2
                WalkingFigureCanvas(phase: phase)
                    .frame(width: 112, height: 76)
            }

            Text("正在载入【\(categoryName)】短剧...")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(TVColors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("catalog.loading")
        .accessibilityLabel("正在载入【\(categoryName)】短剧...")
    }
}

private struct WalkingFigureCanvas: View {
    let phase: Double

    var body: some View {
        let stride = sin(phase)
        let bob = abs(cos(phase)) * 3.5
        let frontHip = stride * 0.62
        let backHip = -stride * 0.62
        let frontKnee = max(0, -cos(phase)) * 0.55 + 0.12
        let backKnee = max(0, cos(phase)) * 0.55 + 0.12
        let frontArm = -stride * 0.52
        let backArm = stride * 0.52
        let trackProgress = phase.truncatingRemainder(dividingBy: .pi * 2) / (.pi * 2)

        Canvas { context, size in
            let centerX = size.width * 0.5
            let groundY = size.height - 10
            let hipY = groundY - 26 - bob
            let shoulderY = hipY - 19
            let shoulderX = centerX + 2.5

            let trackStart = centerX - 38
            let trackWidth: CGFloat = 76
            for i in 0..<4 {
                let raw = (CGFloat(i) / 4.0 - CGFloat(trackProgress)).truncatingRemainder(dividingBy: 1.0)
                let norm = raw < 0 ? raw + 1.0 : raw
                let x = trackStart + norm * trackWidth
                let fade = sin(norm * .pi)
                let dotRect = CGRect(x: x - 2, y: groundY - 2, width: 4, height: 4)
                context.fill(
                    Path(ellipseIn: dotRect),
                    with: .color(TVColors.primary.opacity(0.55 * fade))
                )
            }

            drawLimb(
                in: &context,
                origin: CGPoint(x: shoulderX, y: shoulderY),
                upperLength: 12,
                lowerLength: 10,
                upperAngle: backArm,
                lowerBend: -0.28,
                lineWidth: 4.5,
                color: TVColors.primary.opacity(0.42)
            )

            drawLimb(
                in: &context,
                origin: CGPoint(x: centerX, y: hipY),
                upperLength: 13.5,
                lowerLength: 13,
                upperAngle: backHip,
                lowerBend: backKnee,
                lineWidth: 5,
                color: TVColors.textSecondary.opacity(0.55)
            )

            var torso = Path()
            torso.move(to: CGPoint(x: centerX, y: hipY))
            torso.addLine(to: CGPoint(x: shoulderX, y: shoulderY))
            context.stroke(
                torso,
                with: .color(TVColors.primary),
                style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
            )

            let headCenter = CGPoint(x: shoulderX + 1.5, y: shoulderY - 12.5)
            let headRect = CGRect(x: headCenter.x - 6.5, y: headCenter.y - 6.5, width: 13, height: 13)
            context.fill(Path(ellipseIn: headRect), with: .color(TVColors.primary))

            drawLimb(
                in: &context,
                origin: CGPoint(x: centerX, y: hipY),
                upperLength: 13.5,
                lowerLength: 13,
                upperAngle: frontHip,
                lowerBend: frontKnee,
                lineWidth: 5,
                color: TVColors.textPrimary
            )

            drawLimb(
                in: &context,
                origin: CGPoint(x: shoulderX, y: shoulderY),
                upperLength: 12,
                lowerLength: 10,
                upperAngle: frontArm,
                lowerBend: -0.28,
                lineWidth: 4.5,
                color: TVColors.primaryHover
            )
        }
    }

    private func drawLimb(
        in context: inout GraphicsContext,
        origin: CGPoint,
        upperLength: CGFloat,
        lowerLength: CGFloat,
        upperAngle: Double,
        lowerBend: Double,
        lineWidth: CGFloat,
        color: Color
    ) {
        let joint = CGPoint(
            x: origin.x + CGFloat(sin(upperAngle)) * upperLength,
            y: origin.y + CGFloat(cos(upperAngle)) * upperLength
        )
        let lowerAngle = upperAngle - lowerBend
        let tip = CGPoint(
            x: joint.x + CGFloat(sin(lowerAngle)) * lowerLength,
            y: joint.y + CGFloat(cos(lowerAngle)) * lowerLength
        )

        var path = Path()
        path.move(to: origin)
        path.addLine(to: joint)
        path.addLine(to: tip)
        context.stroke(
            path,
            with: .color(color),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        )
    }
}

#Preview {
    TVCatalogLoadingView(categoryName: "漫剧")
        .background(TVColors.backgroundGradient)
}
