import SwiftUI

extension View {
    /// Standaard sheet-knoppen (vaste conventie): ✕ links (annuleren), ✓ rechts (bevestigen).
    /// Laat `confirm` weg voor alleen een sluitknop.
    ///
    ///     .sheetToolbar(cancel: { dismiss() }, confirm: { Task { await save() } }, confirmDisabled: name.isEmpty)
    func sheetToolbar(cancel: @escaping () -> Void, confirm: (() -> Void)? = nil,
                      confirmDisabled: Bool = false, confirmTitle: String = "Bewaar") -> some View {
        toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuleren", systemImage: "xmark", action: cancel)
            }
            if let confirm {
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmTitle, systemImage: "checkmark", action: confirm)
                        .disabled(confirmDisabled)
                }
            }
        }
    }
}
