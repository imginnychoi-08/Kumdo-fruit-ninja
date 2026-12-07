import SwiftUI

/// Round time, floating at the top centre of your play area.
struct HUDClock: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.status.phase {
        case let .round(secondsLeft): sign(HUDText.clock(seconds: secondsLeft))
        case .practice: sign("FREE PRACTICE")
        default: EmptyView()
        }
    }

    private func sign(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 72, weight: .light).monospacedDigit())
            .hudBoard()
            .hudStyle()
    }
}

/// Combo bar, score, cuts and misses in a column on your right.
struct HUDStats: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.status.phase {
        case .practice, .round, .finished: column(model.status.board)
        default: EmptyView()
        }
    }

    private func column(_ board: ScoreBoard) -> some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 10) {
                label("COMBO", symbol: "flame")
                comboBar(HUDText.comboFraction(board.combo))
                Text("\(board.combo)×  \(HUDText.comboPrompt(board.combo))")
                    .font(.system(size: 30, weight: .light))
            }
            stat("SCORE", symbol: "star", value: board.score)
            stat("CUTS", symbol: "scissors", value: board.cuts)
            HStack(alignment: .top, spacing: 40) {
                stat("MISSES", symbol: "xmark.circle", value: board.misses)
                stat("BOMBS", symbol: "burst", value: board.bombs)
            }
        }
        .frame(width: 380, alignment: .leading)
        .hudBoard()
        .hudStyle()
    }

    private func comboBar(_ fraction: Double) -> some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(.black.opacity(0.3))
            Rectangle().fill(Color(uiColor: Theme.accent)).frame(width: 320 * fraction)
        }
        .frame(width: 320, height: 26)
    }

    private func label(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 26, weight: .semibold))
    }

    private func stat(_ title: String, symbol: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            label(title, symbol: symbol)
            Text(value, format: .number)
                .font(.system(size: 66, weight: .light).monospacedDigit())
        }
    }
}

private extension View {
    /// A see-through slate board, so the text reads against any wall or sky.
    func hudBoard() -> some View {
        padding(.horizontal, 28)
            .padding(.vertical, 18)
            .background(SkyStyle.slate.opacity(0.6), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    /// White with a soft shadow, so it stays readable against a bright room. Never takes taps.
    func hudStyle() -> some View {
        foregroundStyle(.white)
            .shadow(color: .black.opacity(0.8), radius: 2, y: 1)
            .shadow(color: .black.opacity(0.5), radius: 8)
            .allowsHitTesting(false)
    }
}
