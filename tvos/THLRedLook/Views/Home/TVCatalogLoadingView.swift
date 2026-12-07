import Combine
import SwiftUI

public struct TVCatalogLoadingView: View {
    public let categoryName: String

    @State private var arcRotation: Double = 0
    @State private var pulse: Bool = false
    @State private var shimmerPhase: CGFloat = -0.8
    @State private var dotPhase: Int = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 32), count: 6)
    private let dotTimer = Timer.publish(every: 0.28, on: .main, in: .common).autoconnect()

    public init(categoryName: String) {
        self.categoryName = categoryName
    }

    public var body: some View {
        ZStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 36) {
                    ForEach(0..<12, id: \.self) { index in
                        skeletonCard(index: index)
                    }
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 28)
            }
            .scrollDisabled(true)
            .opacity(0.75)

            centerBadge
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("catalog.loading")
        .accessibilityLabel("正在载入【\(categoryName)】短剧...")
        .onAppear {
            arcRotation = 0
            pulse = false
            shimmerPhase = -0.8
            withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                arcRotation = 360
            }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                pulse = true
            }
            withAnimation(.linear(duration: 1.55).repeatForever(autoreverses: false)) {
                shimmerPhase = 1.8
            }
        }
        .onReceive(dotTimer) { _ in
            dotPhase = (dotPhase + 1) % 3
        }
    }

    private func skeletonCard(index: Int) -> some View {
        let isOdd = index % 2 == 1
        return VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(TVColors.surfaceCard)
                    .aspectRatio(0.75, contentMode: .fit)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(TVColors.borderSubtle, lineWidth: 1)
                    )
                    .overlay(
                        shimmerOverlay
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    )

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(TVColors.subtleSurfaceHigh)
                    .frame(width: 82, height: 22)
                    .padding(10)
            }
            .shadow(color: TVColors.cardShadow, radius: 8, x: 0, y: 4)

            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(TVColors.surfaceCard)
                    .frame(height: 20)
                    .frame(maxWidth: .infinity)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(TVColors.borderSubtle, lineWidth: 0.8)
                    )

                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(TVColors.subtleSurfaceHigh)
                    .frame(width: 128, height: 15)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .padding(6)
        .opacity(pulse ? (isOdd ? 0.92 : 0.68) : (isOdd ? 0.68 : 0.92))
    }

    private var shimmerOverlay: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            LinearGradient(
                colors: [
                    TVColors.clear,
                    TVColors.dynamic(lightHex: 0xFFFFFF, darkHex: 0xFFFFFF, lightAlpha: 0.65, darkAlpha: 0.14),
                    TVColors.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(width: width * 0.9)
            .offset(x: shimmerPhase * width)
        }
    }

    private var centerBadge: some View {
        HStack(spacing: 22) {
            ZStack {
                Circle()
                    .stroke(TVColors.primary.opacity(pulse ? 0.08 : 0.36), lineWidth: 2)
                    .frame(width: 64, height: 64)
                    .scaleEffect(pulse ? 1.32 : 0.92)

                Circle()
                    .stroke(TVColors.borderSubtle, lineWidth: 4.5)
                    .frame(width: 56, height: 56)

                Circle()
                    .trim(from: 0.08, to: 0.78)
                    .stroke(
                        AngularGradient(
                            colors: [
                                TVColors.primary.opacity(0.06),
                                TVColors.primary,
                                TVColors.primaryHover
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                    )
                    .frame(width: 56, height: 56)
                    .rotationEffect(.degrees(arcRotation))

                Image(systemName: "sparkles.tv")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(TVColors.primary)
                    .scaleEffect(pulse ? 1.06 : 0.94)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("正在载入【\(categoryName)】短剧")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundColor(TVColors.textPrimary)

                HStack(spacing: 8) {
                    Text("精彩内容加载中")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(TVColors.textSecondary)

                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { idx in
                            Circle()
                                .fill(TVColors.primary)
                                .frame(width: 6, height: 6)
                                .opacity(dotPhase == idx ? 1.0 : 0.28)
                                .offset(y: dotPhase == idx ? -3 : 0)
                                .animation(.easeInOut(duration: 0.22), value: dotPhase)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 24)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(TVColors.surfaceCard.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(TVColors.borderMedium, lineWidth: 1.2)
        )
        .shadow(color: TVColors.cardShadow, radius: 24, x: 0, y: 10)
    }
}

#Preview {
    TVCatalogLoadingView(categoryName: "漫剧")
        .background(TVColors.backgroundGradient)
}
