import SwiftUI

/// Betekenis van een status, met vaste kleur en standaard-icoon.
enum StatusKind: Hashable {
    case ok, warn, fail, info, neutral

    var color: Color {
        switch self {
        case .ok: .green
        case .warn: .orange
        case .fail: .red
        case .info: .blue
        case .neutral: .gray
        }
    }

    var systemImage: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .warn: "exclamationmark.triangle.fill"
        case .fail: "xmark.octagon.fill"
        case .info: "info.circle.fill"
        case .neutral: "circle.fill"
        }
    }
}

/// Gekleurde pil met tekst (en optioneel icoon): `StatusBadge("OK", kind: .ok)`.
struct StatusBadge: View {
    let text: String
    var kind: StatusKind = .neutral
    /// `nil` = geen icoon; gebruik `kind.systemImage` voor het standaard-icoon.
    var systemImage: String?

    init(_ text: String, kind: StatusKind = .neutral, systemImage: String? = nil) {
        self.text = text
        self.kind = kind
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(kind.color)
        .background(kind.color.opacity(0.15), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Klein gekleurd bolletje (bijv. online/offline).
struct StatusDot: View {
    var kind: StatusKind
    var size: CGFloat = 9

    var body: some View {
        Circle().fill(kind.color).frame(width: size, height: size)
    }
}

#Preview {
    VStack {
        StatusBadge("OK", kind: .ok)
        StatusBadge("Let op", kind: .warn, systemImage: StatusKind.warn.systemImage)
        StatusBadge("Mislukt", kind: .fail)
        StatusBadge("Info", kind: .info)
        StatusDot(kind: .ok)
    }
}
