import SwiftUI
import UIKit

// MARK: - Toast (korte bevestiging of fout, zoals de webversie)

struct MSToast: Equatable {
    var text: String
    var isError = false
    let id = UUID()

    static func error(_ error: Error) -> MSToast { MSToast(text: error.localizedDescription, isError: true) }
}

extension View {
    func msToast(_ toast: Binding<MSToast?>) -> some View { modifier(MSToastModifier(toast: toast)) }
}

private struct MSToastModifier: ViewModifier {
    @Binding var toast: MSToast?

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let t = toast {
                Label(t.text, systemImage: t.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(t.isError ? Color.red : Color.primary)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { withAnimation { toast = nil } }
                    .task(id: t.id) {
                        if t.isError { Haptics.error() } else { Haptics.success() }
                        try? await Task.sleep(for: .seconds(t.isError ? 7 : 3))
                        if toast?.id == t.id { withAnimation { toast = nil } }
                    }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: toast)
    }
}

// MARK: - Flow layout voor chips

struct MSFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            var sz = s.sizeThatFits(.unspecified)
            sz.width = min(sz.width, maxW)
            if x > 0 && x + sz.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: proposal.width ?? width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            var sz = s.sizeThatFits(.unspecified)
            sz.width = min(sz.width, bounds.width)
            if x > bounds.minX && x + sz.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

struct MSChip: View {
    let text: String
    var tint: Color = .secondary
    var onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            if let onDelete {
                Button(action: onDelete) { Image(systemName: "xmark").font(.caption2.weight(.bold)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Verwijder \(text)")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

// MARK: - Afbeeldingen

/// Advertentiefoto in een vast kader: de foto vult het kader (bijgesneden, nooit uitgerekt) en wordt
/// met continue hoeken afgesneden. Laden/geen foto toont een even groot vlak, zodat rijen niet verspringen.
/// Geef de maat mee via `.frame(width:height:)` of `aspectRatio` (zie `MSThumb`).
struct MSListingImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 12

    var body: some View {
        Rectangle()
            .fill(Color(.tertiarySystemFill))
            .overlay {
                if let url {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        case .failure: placeholder
                        default: ProgressView().controlSize(.small)
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Image(systemName: "photo").font(.title3).foregroundStyle(.tertiary)
    }
}

/// Vaste 4:3-miniatuur voor lijstrijen, optioneel met rangnummer linksboven.
struct MSThumb: View {
    let url: URL?
    var width: CGFloat = 88
    var rank: Int?

    var body: some View {
        MSListingImage(url: url, cornerRadius: 10)
            .frame(width: width, height: (width * 3 / 4).rounded())
            .overlay(alignment: .topLeading) {
                if let rank { MSRankBadge(rank: rank).padding(5) }
            }
    }
}

/// "#2"-labeltje op een foto.
struct MSRankBadge: View {
    let rank: Int

    var body: some View {
        Text("#\(rank)")
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.blue, in: Capsule())
            .accessibilityLabel("Plaats \(rank)")
    }
}

// MARK: - Callout

/// Melding in een lijstrij (fout, waarschuwing, info): gekleurd symbool, titel en tekst in één stijl.
struct MSCallout<Actions: View>: View {
    let title: String
    let message: String
    var kind: StatusKind = .warn
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: kind.systemImage)
                .foregroundStyle(kind.color)
                .font(.body.weight(.semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(message).font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                actions()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}

extension MSCallout where Actions == EmptyView {
    init(title: String, message: String, kind: StatusKind = .warn) {
        self.init(title: title, message: message, kind: kind) { EmptyView() }
    }
}

// MARK: - Link-acties

struct MSLinkMenu: View {
    let url: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let url {
            Button("Bekijk op Marktplaats", systemImage: "safari") { openURL(url) }
            Button("Kopieer link", systemImage: "doc.on.doc") {
                UIPasteboard.general.url = url
                Haptics.success()
            }
            ShareLink(item: url) { Label("Deel", systemImage: "square.and.arrow.up") }
        }
    }
}
