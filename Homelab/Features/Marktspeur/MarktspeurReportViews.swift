import SwiftUI
import UIKit

/// Het rapport van Claude als lijstsecties: eerste keus (groot), de rest van de top, en wat bewust afviel.
struct MSReportSections: View {
    let report: MSReport?
    var busy = false

    var body: some View {
        if let report {
            if let summary = report.summary {
                Section {
                    Text(summary).font(.body).textSelection(.enabled)
                } header: {
                    Label("Samenvatting van Claude", systemImage: "sparkles")
                }
            }
            if report.top.isEmpty {
                if let note = report.honestNote { honestNote(note) }
                Section {
                    ContentUnavailableView("Geen geschikte advertenties", systemImage: "tray",
                                           description: Text("Op dit moment voldoet niets aan je eisen. Marktspeur blijft zoeken."))
                }
            } else {
                MSHeroSection(item: report.top[0], columns: report.columns, firstChoice: report.firstChoice)
                if let note = report.honestNote { honestNote(note) }
                if report.top.count > 1 {
                    Section("Ook het overwegen waard") {
                        ForEach(Array(report.top.enumerated().dropFirst()), id: \.offset) { i, t in
                            MSRankRow(item: t, index: i, columns: report.columns)
                        }
                    }
                }
            }
            if !report.excluded.isEmpty {
                Section {
                    DisclosureGroup {
                        ForEach(Array(report.excluded.enumerated()), id: \.offset) { _, e in
                            MSExcludedRow(item: e)
                        }
                    } label: {
                        Label("\(report.excluded.count) bewust afgevallen", systemImage: "line.3.horizontal.decrease.circle")
                    }
                }
            }
        } else {
            Section {
                ContentUnavailableView {
                    Label(busy ? "Even geduld" : "Nog geen rapport", systemImage: busy ? "hourglass" : "magnifyingglass")
                } description: {
                    Text(busy ? "Marktspeur zoekt nu op Marktplaats en laat Claude de advertenties beoordelen. Dit duurt meestal een paar minuten."
                              : "Start een zoekronde om het eerste overzicht te maken.")
                }
            }
        }
    }

    private func honestNote(_ note: String) -> some View {
        Section {
            MSCallout(title: "Eerlijk gezegd", message: note, kind: .warn)
        }
    }
}

// MARK: - Eerste keus

private struct MSHeroSection: View {
    let item: MSTopItem
    let columns: [String]
    let firstChoice: String?
    @Environment(\.openURL) private var openURL
    @State private var expanded = false

    /// Als de eerste-keus-tekst de lead is, staat `why` in de details; anders is `why` al de lead.
    private var detailItem: MSTopItem {
        var r = item
        if firstChoice == nil { r.why = nil }
        return r
    }

    var body: some View {
        let l = item.listing
        Section {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    if let url = l.url { openURL(url) }
                } label: {
                    MSListingImage(url: l.image, cornerRadius: 0)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .topLeading) {
                            HStack(spacing: 6) {
                                Text("Eerste keus")
                                if let m = item.movement(at: 0) { Text(m.0) }
                            }
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .glassEffect(.regular, in: .capsule)
                            .padding(12)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open advertentie op Marktplaats")

                VStack(alignment: .leading, spacing: 12) {
                    Text(item.name).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(MSFormat.euro(l.priceCents)).font(.title.weight(.bold)).monospacedDigit()
                        Text([l.priceTypeText, l.whereText].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    let specs = Array(zip(columns, item.specs).prefix(4))
                    if !specs.isEmpty {
                        MSFlowLayout(spacing: 6) {
                            ForEach(Array(specs.enumerated()), id: \.offset) { _, kv in
                                HStack(spacing: 4) {
                                    Text(kv.0).foregroundStyle(.secondary)
                                    Text(kv.1).fontWeight(.semibold)
                                }
                                .font(.caption)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                        }
                    }

                    if let lead = firstChoice ?? item.why {
                        Text(lead).font(.body).fixedSize(horizontal: false, vertical: true)
                    }

                    if expanded {
                        MSDetailBlock(item: detailItem, columns: columns, withSpecs: false)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if !item.redFlags.isEmpty && !expanded {
                        Label("\(item.redFlags.count) \(item.redFlags.count == 1 ? "aandachtspunt" : "aandachtspunten") in de details",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.orange)
                    }

                    ActionButtonRow {
                        ActionButton("Bekijk", systemImage: "safari", prominent: true) {
                            if let url = l.url { openURL(url) }
                        }
                        .disabled(l.url == nil)
                        ActionButton(expanded ? "Minder" : "Details",
                                     systemImage: expanded ? "chevron.up" : "chevron.down") {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { expanded.toggle() }
                            Haptics.tap()
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .listRowInsets(EdgeInsets())
            .contextMenu { MSLinkMenu(url: l.url) }
        }
    }
}

// MARK: - Overige top

private struct MSRankRow: View {
    let item: MSTopItem
    let index: Int
    let columns: [String]

    var body: some View {
        let l = item.listing
        DisclosureGroup {
            MSDetailBlock(item: item, columns: columns, withSpecs: true)
                .padding(.vertical, 4)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                MSThumb(url: l.image, width: 80, rank: index + 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(MSFormat.euro(l.priceCents))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        if let m = item.movement(at: index) { StatusBadge(m.0, kind: m.1) }
                        if !item.redFlags.isEmpty {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .accessibilityLabel("Let op")
                        }
                    }
                    let specs = item.specs.prefix(2).filter { !$0.isEmpty }.joined(separator: " · ")
                    Text([l.city, specs].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 2)
        }
        .contextMenu { MSLinkMenu(url: l.url) }
    }
}

// MARK: - Uitklapblok met Claude's oordeel

struct MSDetailBlock: View {
    let item: MSTopItem
    let columns: [String]
    var withSpecs = true
    @Environment(\.openURL) private var openURL
    @State private var copied = false

    var body: some View {
        let l = item.listing
        VStack(alignment: .leading, spacing: 10) {
            if withSpecs && !columns.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { j, c in
                        GridRow {
                            Text(c).foregroundStyle(.secondary)
                            Text(j < item.specs.count && !item.specs[j].isEmpty ? item.specs[j] : "–")
                        }
                        .font(.subheadline)
                    }
                }
            }
            if let why = item.why {
                Text(why).font(.subheadline)
            }
            if let d = item.drawback {
                (Text("Nadeel").bold() + Text(" · \(d)"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let p = item.priceNote {
                Label { Text(p) } icon: { Image(systemName: "eurosign.circle") }
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !item.redFlags.isEmpty {
                MSFlowLayout(spacing: 6) {
                    ForEach(item.redFlags, id: \.self) { f in
                        Label(f, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }
            }
            if !item.questions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Vragen voor de verkoper").font(.footnote.weight(.semibold))
                        Spacer()
                        Button(copied ? "Gekopieerd" : "Kopieer", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = item.questions.joined(separator: "\n")
                            Haptics.success()
                            copied = true
                            Task { try? await Task.sleep(for: .seconds(1.6)); copied = false }
                        }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                    }
                    ForEach(Array(item.questions.enumerated()), id: \.offset) { i, q in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(i + 1).").monospacedDigit().foregroundStyle(.secondary)
                            Text(q)
                        }
                        .font(.subheadline)
                    }
                }
                .padding(12)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            HStack(spacing: 10) {
                if let s = l.sellerName { Label(s, systemImage: "person").lineLimit(1) }
                if let d = l.date { Label(d, systemImage: "calendar").lineLimit(1) }
                if let score = item.score { MSScoreBadge(score: score) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if withSpecs, let url = l.url {
                Button {
                    openURL(url)
                } label: {
                    Label("Bekijk op Marktplaats", systemImage: "safari")
                }
                .buttonStyle(.glass)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MSScoreBadge: View {
    let score: Int

    var body: some View {
        let kind: StatusKind = score >= 70 ? .ok : score >= 50 ? .info : .warn
        StatusBadge("Score \(score)/100", kind: kind)
    }
}

// MARK: - Afgevallen

private struct MSExcludedRow: View {
    let item: MSExcluded
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = item.url { openURL(url) }
        } label: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.subheadline).foregroundStyle(.primary).lineLimit(2)
                    Text(item.reason).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let c = item.priceCents, c > 0 {
                    Text(MSFormat.euro(c)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { MSLinkMenu(url: item.url) }
    }
}

// MARK: - Advertentie in de feed ("Alles")

struct MSListingRow: View {
    let listing: MSListing
    @Environment(\.openURL) private var openURL

    var body: some View {
        let l = listing.snap
        Button {
            if let url = l.url { openURL(url) }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                MSThumb(url: l.image, width: 96, rank: listing.rank)
                VStack(alignment: .leading, spacing: 3) {
                    Text(l.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(l.priceText).font(.headline).monospacedDigit().foregroundStyle(.primary)
                        if (l.priceCents ?? 0) > 0, !l.priceTypeText.isEmpty {
                            Text(l.priceTypeText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if listing.isNew { StatusBadge("Nieuw", kind: .ok) }
                    }
                    Text([l.whereText, l.date ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let reason = listing.excludedReason {
                        Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(listing.active ? 1 : 0.75)
        .contextMenu { MSLinkMenu(url: l.url) }
    }
}
