import SwiftUI

/// Round time, floating at the top centre of your play area.
struct HUDClock: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.status.phase {
            case let .round(secondsLeft): Text(HUDText.clock(seconds: secondsLeft))
            case .practice: Text("FREE PRACTICE")
            case .finished: Text("TIME")
            default: EmptyView()
            }
        }
        .font(.system(size: 72, weight: .light).monospacedDigit())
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
            stat("MISSES", symbol: "xmark.circle", value: board.misses)
        }
        .frame(width: 380, alignment: .leading)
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
    /// White with a soft shadow, so it stays readable against a bright room. Never takes taps.
    func hudStyle() -> some View {
        foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55), radius: 5, y: 1)
            .allowsHitTesting(false)
    }
}
