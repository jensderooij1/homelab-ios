import SwiftUI
import UIKit

/// Detail van één upload: status, importresultaat per rekening, en de transacties die Claude
/// heeft ingedeeld met een keuzemenu om de categorie te corrigeren
/// (`POST /api/fleet/uploads/{id}/recategorize` → Actual + onthouden voor die winkel).
struct ActualUploadDetailView: View {
    let store: ActualStore
    let uploadID: Int

    @Environment(APIClient.self) private var api
    @Environment(AuthManager.self) private var auth
    @State private var query = ""

    var body: some View {
        Group {
            if let upload = store.upload(id: uploadID) {
                content(upload)
            } else if store.uploads.isLoading {
                LoadingView()
            } else {
                EmptyStateView("Upload niet gevonden", systemImage: "doc.questionmark",
                               message: "Deze upload staat niet meer in de lijst van recente uploads.")
            }
        }
        .navigationTitle(store.upload(id: uploadID)?.bank ?? "Upload")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.load(api: api) }
    }

    @ViewBuilder private func content(_ upload: ActualUpload) -> some View {
        let items = upload.ai?.items ?? []
        let list = List {
            headerSection(upload)
            statusSections(upload)
            if upload.status == .ok {
                resultSections(upload)
                aiSections(upload)
            }
            Section {
            } footer: {
                Text("\(uploader(upload.user)) · \(upload.size.formattedBytes)")
            }
        }
        .listStyle(.insetGrouped)
        .animation(.smooth, value: upload.status)

        if items.count > 8 {
            list.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: "Zoek transactie of categorie")
        } else {
            list
        }
    }

    // MARK: - Kop

    private func headerSection(_ upload: ActualUpload) -> some View {
        Section {
            HStack(spacing: 14) {
                ActualBankIcon(bank: ActualBank(displayName: upload.bank), size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(upload.filename)
                        .font(.headline)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Text([upload.bank, ActualFormat.when(upload.date)].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        StatusBadge(upload.badgeLabel, kind: upload.badgeKind,
                                    systemImage: upload.status.isBusy ? nil : upload.badgeKind.systemImage)
                        if upload.status.isBusy { ProgressView().controlSize(.mini) }
                    }
                }
            }
            .padding(.vertical, 4)
            if !upload.summary.isEmpty, upload.status == .ok {
                Text(upload.summary)
                    .font(.subheadline)
            }
        }
    }

    // MARK: - Status

    @ViewBuilder private func statusSections(_ upload: ActualUpload) -> some View {
        switch upload.status {
        case .error:
            Section {
                ActualErrorText(upload.error ?? "Onbekende fout")
            } header: {
                Label("Import mislukt", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
            }
        case .stuck:
            Section {
                Text("Het bestand staat in de map \"\(upload.bank ?? "?")\", maar de importer heeft het na 3 minuten nog niet verwerkt. Waarschijnlijk staat de importer stil.")
                    .font(.subheadline)
            } header: {
                Label("Niet opgepakt", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        case .categorizing:
            Section {
                HStack(alignment: .top, spacing: 12) {
                    ProgressView()
                    Text("Geïmporteerd. Claude deelt nu de transacties in die de vaste regels niet herkenden; dat duurt meestal minder dan een minuut.")
                        .font(.subheadline)
                }
            }
        case .sent, .processing:
            Section {
                HStack(alignment: .top, spacing: 12) {
                    ProgressView()
                    Text("De importer kijkt elke 10 seconden of er iets nieuws is.")
                        .font(.subheadline)
                }
            }
        case .ok, .other:
            EmptyView()
        }
    }

    // MARK: - Importresultaat

    @ViewBuilder private func resultSections(_ upload: ActualUpload) -> some View {
        let active = upload.result.filter { !$0.skipped }
        if upload.result.isEmpty {
            Section {
                Text("Geen transacties in dit bestand.").foregroundStyle(.secondary)
            }
        } else {
            if active.count > 1 {
                Section("Totaal") {
                    ActualCountsGrid(added: upload.totalAdded, updated: upload.totalUpdated,
                                     categorized: upload.totalCategorized, uncategorized: upload.totalUncategorized)
                    LabeledContent("Regels", value: "\(upload.totalRows)")
                }
            }
            Section(upload.result.count == 1 ? "Rekening" : "Rekeningen") {
                ForEach(Array(upload.result.enumerated()), id: \.offset) { _, r in
                    ActualAccountRow(result: r)
                }
            }
        }
    }

    // MARK: - Claude

    @ViewBuilder private func aiSections(_ upload: ActualUpload) -> some View {
        if let ai = upload.ai {
            if let error = ai.error {
                Section {
                    ActualErrorText(error)
                } header: {
                    Label("Claude kon niet indelen", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } footer: {
                    Text("Deze transacties staan zonder categorie in Actual. Zeg tegen Claude Code \"categoriseer Actual\" of deel ze zelf in.")
                }
            } else if !ai.items.isEmpty {
                let shown = filtered(ai.items)
                Section {
                    if shown.isEmpty {
                        Text("Geen transacties gevonden voor \"\(query)\".").foregroundStyle(.secondary)
                    }
                    ForEach(shown) { item in
                        ActualAIRow(item: item, categories: ai.categories,
                                    busy: store.recategorizing.contains(item.id)) { category in
                            Task { await store.recategorize(uploadID: upload.id, item: item, to: category, api: api) }
                        }
                    }
                } header: {
                    Text("Ingedeeld door Claude (\(ai.items.count))")
                } footer: {
                    Text("Klopt er iets niet? Kies de juiste categorie. Actual wordt meteen bijgewerkt en de keuze wordt onthouden voor die winkel.")
                }
            }
        }
    }

    /// Apparaatnaam als uploader (deelmenu-snelkoppeling met een apparaat-account) → "Geüpload via <apparaat>";
    /// eigen account → je naam.
    private static let deviceNames = ["iPhone", "iPad", "Mac"]

    private func uploader(_ user: String?) -> String {
        guard let user, !user.isEmpty else { return "Geüpload" }
        if let device = Self.deviceNames.first(where: { $0.lowercased() == user.lowercased() }) {
            return "Geüpload via \(device)"
        }
        if let me = auth.user, me.username == user { return "Geüpload door \(me.displayName)" }
        return "Geüpload door \(user.prefix(1).uppercased() + user.dropFirst())"
    }

    private func filtered(_ items: [ActualAIItem]) -> [ActualAIItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        return items.filter { t in
            [t.merchant, t.payee, t.category, t.reason, t.account].contains { field in
                field?.localizedStandardContains(q) ?? false
            }
        }
    }
}

// MARK: - Onderdelen

/// Foutmelding in monospace, selecteerbaar.
private struct ActualErrorText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote.monospaced())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Vier tellers naast elkaar: nieuw / bijgewerkt / met categorie / zonder.
private struct ActualCountsGrid: View {
    let added: Int
    let updated: Int
    let categorized: Int
    let uncategorized: Int

    var body: some View {
        HStack(spacing: 0) {
            cell("\(added)", "nieuw", .primary)
            cell("\(updated)", "bijgewerkt", .primary)
            cell("\(categorized)", "met categorie", .green)
            cell("\(uncategorized)", "zonder", uncategorized > 0 ? .orange : .secondary)
        }
        .padding(.vertical, 4)
    }

    private func cell(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct ActualAccountRow: View {
    let result: ActualAccountResult

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(result.account).font(.body.weight(.semibold))
            if result.skipped {
                Text("\(result.reason ?? "Overgeslagen") (\(ActualFormat.plural(result.rows, "regel", "regels")))")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            } else {
                ActualCountsGrid(added: result.added, updated: result.updated,
                                 categorized: result.categorized, uncategorized: result.uncategorized)
                if let from = result.from {
                    Text("\(ActualFormat.plural(result.rows, "regel", "regels")) van \(ActualFormat.day(from)) t/m \(ActualFormat.day(result.to))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Eén door Claude ingedeelde transactie met categorie-keuzemenu.
private struct ActualAIRow: View {
    let item: ActualAIItem
    let categories: [String]
    let busy: Bool
    let change: (String) -> Void

    private var options: [String] {
        categories.contains(item.category) || item.category.isEmpty ? categories : [item.category] + categories
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 4) {
                    Text(ActualFormat.day(item.date))
                    Text("·")
                    Text(ActualFormat.euro(cents: item.amount))
                        .monospacedDigit()
                        .foregroundStyle(item.amount > 0 ? Color.green : Color.secondary)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                if let reason = item.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            if busy {
                ProgressView()
            } else {
                Menu {
                    Picker("Categorie", selection: Binding(get: { item.category }, set: { new in
                        guard new != item.category else { return }
                        Haptics.selection()
                        change(new)
                    })) {
                        ForEach(options, id: \.self) { Text($0).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        if item.corrected { Image(systemName: "checkmark.circle.fill") }
                        Text(item.category.isEmpty ? "Kies…" : item.category)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(item.corrected ? Color.green : Color.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background((item.corrected ? Color.green : Color.accentColor).opacity(0.12), in: Capsule())
                }
                .accessibilityLabel("Categorie voor \(item.displayName): \(item.category)")
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            if let payee = item.payee, !payee.isEmpty {
                Button("Kopieer omschrijving", systemImage: "doc.on.doc") { UIPasteboard.general.string = payee }
            }
            if let account = item.account { Text(account) }
        }
    }
}
