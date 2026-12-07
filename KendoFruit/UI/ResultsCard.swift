import SwiftUI

/// The end-of-round card: three stars, your total and another go.
struct ResultsCard: View {
    private static let cream = Color(red: 0.98, green: 0.96, blue: 0.94)
    private static let ink = Color(red: 0.34, green: 0.12, blue: 0.20)
    private static let gold = Color(red: 1.0, green: 0.76, blue: 0.10)
    private static let green = Color(red: 0.28, green: 0.76, blue: 0.10)

    @Environment(AppModel.self) private var model

    var body: some View {
        if model.status.phase == .finished {
            card(model.status.board)
        }
    }

    private func card(_ board: ScoreBoard) -> some View {
        VStack(spacing: 20) {
            Text(model.level.title.uppercased())
                .font(.title.weight(.heavy))
                .foregroundStyle(Self.ink)
                .padding(.horizontal, 56)
                .padding(.vertical, 12)
                .background(Self.gold, in: RoundedRectangle(cornerRadius: 14))
            stars(StarRating.stars(for: board))
            VStack(spacing: 16) {
                Label("\(board.cuts) cuts", systemImage: "scissors")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                VStack(spacing: 2) {
                    Text(model.isNewBest ? "NEW HIGH SCORE!" : "TOTAL SCORE").font(.headline)
                    Text(board.score, format: .number)
                        .font(.system(size: 60, weight: .heavy, design: .rounded))
                    Text("High score \(model.bestScore)").font(.subheadline)
                }
                .frame(maxWidth: .infinity)
                .padding(14)
                .background(.black.opacity(0.06), in: Capsule())
            }
            .foregroundStyle(Self.ink)
            .padding(24)
            .background(Self.cream, in: RoundedRectangle(cornerRadius: 36))
            Button("TRY AGAIN") { model.startRound() }
                .buttonStyle(ChunkyButtonStyle(color: Self.green))
            Button("Back to menu") { model.stop() }
                .buttonStyle(ChunkyButtonStyle(color: SkyStyle.back))
        }
        .padding(28)
        .frame(width: 460)
        .background(SkyStyle.wood, in: RoundedRectangle(cornerRadius: 40))
    }

    /// The middle star sits higher and larger.
    private func stars(_ earned: Double) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            ForEach(0..<3, id: \.self) { index in
                star(fill: min(max(earned - Double(index), 0), 1), size: index == 1 ? 108 : 80)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(earned.formatted()) of 3 stars")
    }

    private func star(fill: Double, size: CGFloat) -> some View {
        Image(systemName: "star.fill")
            .resizable()
            .frame(width: size, height: size)
            .foregroundStyle(.white.opacity(0.45))
            .overlay {
                Image(systemName: "star.fill")
                    .resizable()
                    .foregroundStyle(Self.gold)
                    .mask(alignment: .leading) { Rectangle().frame(width: size * fill) }
            }
    }
}
