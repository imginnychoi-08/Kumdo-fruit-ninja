import SwiftUI

/// The sky island's menu look: wooden signs, slate boards and chunky buttons.
enum SkyStyle {
    static let wood = Color(red: 0.40, green: 0.31, blue: 0.24)
    static let slate = Color(red: 0.22, green: 0.22, blue: 0.24)
    static let go = Color(red: 0.17, green: 0.58, blue: 0.33)
    static let back = Color(red: 0.46, green: 0.22, blue: 0.22)
    static let gold = Color(red: 0.74, green: 0.57, blue: 0.17)
    static let silver = Color(red: 0.55, green: 0.58, blue: 0.62)
    static let impossible = Color(red: 0.50, green: 0.22, blue: 0.72)
    static let bronze = Color(red: 0.56, green: 0.34, blue: 0.22)
}

/// A solid block with a darker lower edge. It lights up when you look at it.
struct ChunkyButtonStyle: ButtonStyle {
    var color = SkyStyle.wood
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        configuration.label
            .font(.title3.weight(.bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 60)
            .padding(.horizontal, 12)
            .background(color, in: shape)
            .background(shape.fill(color).brightness(-0.2).offset(y: 6))
            .contentShape(.hoverEffect, shape)
            .hoverEffect()
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .padding(.bottom, 6)
    }
}

/// A titled slate board hung under a wooden plank.
struct SignBoard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Label(title, systemImage: symbol)
                .font(.title2.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(SkyStyle.wood)
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(SkyStyle.slate.opacity(0.94))
        }
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
