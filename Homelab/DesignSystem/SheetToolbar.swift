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

extension View {
    /// ✓ rechtsboven op een doorgeschoven pagina (bijv. een subpagina van Instellingen): de terugknop
    /// staat al links, dus geen ✕. Toont een spinner zolang `busy` waar is.
    ///
    ///     .confirmToolbar("Bewaar", disabled: !changed, busy: saving) { Task { await save() } }
    func confirmToolbar(_ title: String = "Bewaar", disabled: Bool = false, busy: Bool = false,
                        action: @escaping () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if busy {
                    ProgressView()
                } else {
                    Button(title, systemImage: "checkmark", action: action)
                        .disabled(disabled)
                }
            }
        }
    }
}
