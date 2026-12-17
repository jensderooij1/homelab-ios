#if DEBUG
import SwiftUI

/// DEBUG-only: knoppenrijen in een insetGrouped List naast elkaar, om de grijze band (light mode,
/// glas in een kaartloze lijstrij) te controleren. Launch-arg `-HomelabDemoBandLab` (SHOTS_TAB=lab).
struct ButtonBandLab: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Oud: rij + metricGridRow (band)") {
                    ActionButtonRow { buttons }.metricGridRow()
                }
                ActionButtonSection(stacked: true) {
                    ActionButton("Nu bijwerken", systemImage: "arrow.down.circle", prominent: true) {}
                    ActionButton("Schijfcontrole", systemImage: "internaldrive") {}
                    ActionButton("Proefdraai", systemImage: "checklist") {}
                } footer: {
                    Text("ActionButtonSection(stacked: true) met footer")
                }
                Section("Kaart ter vergelijking") { Text("Randen moeten gelijk lopen") }
                ActionButtonSection { buttons }
                Section("In een witte kaartrij") {
                    ActionButtonRow { buttons }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Band-lab")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder private var buttons: some View {
        ActionButton("Nu zoeken", systemImage: "play.fill", prominent: true) {}
        ActionButton("Bewerken", systemImage: "pencil") {}
    }
}
#endif
