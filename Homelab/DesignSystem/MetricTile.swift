import SwiftUI

/// Grote waarde met label eronder ("tegel"), zoals in Gezondheid/Fitness.
/// Gebruik ze in een `MetricGrid`, dan zijn alle tegels in een rij even hoog.
struct MetricTile: View {
    let value: String
    let label: String
    var tint: Color?
    var systemImage: String?
    /// Maximaal aantal regels voor het label. Gebruik 1 in een raster met korte labels (3 kolommen):
    /// dan krimpt de tekst iets in plaats van af te breken, en blijven alle tegels even hoog en gevuld.
    var labelLines: Int

    init(_ value: String, label: String, tint: Color? = nil, systemImage: String? = nil, labelLines: Int = 2) {
        self.value = value
        self.label = label
        self.tint = tint
        self.systemImage = systemImage
        self.labelLines = labelLines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint ?? .secondary)
                    .padding(.bottom, 4)
            }
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(tint ?? .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(labelLines)
                .minimumScaleFactor(labelLines == 1 ? 0.7 : 1)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: DS.tileRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Raster van `MetricTile`s: vaste kolommen (2 op iPhone, 3 bij `columns: 3`), gelijke hoogte per rij.
/// In een `List`: zet hem in een eigen `Section` en gebruik `.metricGridRow()` zodat de tegels
/// precies op de kaartranden van de lijst uitlijnen (geen kaart-in-kaart).
///
///     Section { MetricGrid(tiles) }.metricGridRow()
struct MetricGrid: View {
    let tiles: [MetricTile]
    var columns: Int = 2

    init(_ tiles: [MetricTile], columns: Int = 2) {
        self.tiles = tiles
        self.columns = columns
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var effectiveColumns: Int { typeSize.isAccessibilitySize ? 1 : max(1, columns) }

    var body: some View {
        let rows = stride(from: 0, to: tiles.count, by: effectiveColumns).map {
            Array(tiles[$0..<min($0 + effectiveColumns, tiles.count)])
        }
        Grid(horizontalSpacing: DS.tileSpacing, verticalSpacing: DS.tileSpacing) {
            ForEach(rows.indices, id: \.self) { r in
                GridRow {
                    ForEach(rows[r].indices, id: \.self) { i in rows[r][i] }
                    // Lege cellen vullen, zodat de laatste rij dezelfde kolombreedte houdt
                    ForEach(0..<(effectiveColumns - rows[r].count), id: \.self) { _ in
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
        }
    }
}

extension View {
    /// Rij zonder eigen kaart en zonder insets, voor tegels/kaarten die zelf een achtergrond hebben.
    func metricGridRow() -> some View {
        self
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
    }
}

/// Gedeelde maten, zodat tegels, kaarten en knoppen overal gelijk zijn.
enum DS {
    /// Hoekradius van tegels/kaarten in een lijst (continue hoeken).
    static let tileRadius: CGFloat = 18
    /// Ruimte tussen tegels in een raster.
    static let tileSpacing: CGFloat = 12
    /// Hoekradius van kleine icoontegels (36 pt), zoals in Instellingen.
    static let iconTileRadius: CGFloat = 8
}

#Preview {
    List {
        Section {
            MetricGrid([
                MetricTile("76%", label: "schijf · 2,9 GB van 3,9 GB", tint: .green),
                MetricTile("zo 13 dec", label: "laatst bijgewerkt"),
                MetricTile("3,3 GB", label: "opgeruimd in 30 dagen"),
            ])
        }
        .metricGridRow()
    }
}
