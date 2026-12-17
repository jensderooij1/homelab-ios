import SwiftUI

/// Lege toestand (wrapper om `ContentUnavailableView`), optioneel met actieknop.
struct EmptyStateView: View {
    let title: String
    var systemImage: String = "tray"
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, systemImage: String = "tray", message: String? = nil,
         actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.glass)
            }
        }
    }
}

/// Gecentreerde spinner met optionele tekst.
struct LoadingView: View {
    var text: String? = "Laden…"

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            if let text { Text(text).font(.footnote).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Rode foutbalk met optionele "Opnieuw"-knop. Voor fouten bóven bestaande inhoud
/// (bijv. verversen mislukt); voor een volledig leeg scherm: `EmptyStateView`.
struct ErrorBanner: View {
    let message: String
    var retry: (() async -> Void)?

    init(_ message: String, retry: (() async -> Void)? = nil) {
        self.message = message
        self.retry = retry
    }

    init(_ error: Error, retry: (() async -> Void)? = nil) {
        self.init(error.localizedDescription, retry: retry)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            Text(message).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            if let retry {
                Button("Opnieuw") { Task { await retry() } }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
            }
        }
        .padding(12)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack {
        ErrorBanner("Kan de server niet bereiken.") {}
        LoadingView()
        EmptyStateView("Niets gevonden", systemImage: "magnifyingglass", message: "Probeer een andere zoekterm.")
    }
}
