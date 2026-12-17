import SwiftUI
import UIKit

// MARK: - Bankicoon

/// Vierkant bankicoon: initialen van de bank op een vaste kleur (afgeleid van de naam).
/// Zonder bank een grijze tegel met een SF Symbol (standaard een bankgebouw).
struct ActualBankIcon: View {
    let bank: ActualBank?
    var size: CGFloat = 34
    /// Symbool als de bank (nog) onbekend is.
    var placeholderSymbol = "building.columns.fill"

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(fill)
            .frame(width: size, height: size)
            .overlay {
                if let bank {
                    glyph(Self.initials(bank.displayName))
                } else {
                    Image(systemName: placeholderSymbol)
                        .font(.system(size: size * 0.46, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(bank?.displayName ?? "Onbekende bank")
    }

    /// Eerste woord, max. 3 tekens ("Voorbeeld Bank" → "Voo").
    static func initials(_ name: String) -> String {
        let word = name.split(separator: " ").first.map(String.init) ?? name
        return String(word.prefix(word.count <= 3 ? 3 : 1))
    }

    private func glyph(_ text: String) -> some View {
        Text(text)
            .font(.system(size: size * 0.38, weight: .heavy, design: .rounded))
            .tracking(-0.3)
            .foregroundStyle(.white)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .padding(2)
    }

    private var fill: AnyShapeStyle {
        guard let bank else { return AnyShapeStyle(Color.gray.gradient) }
        // Stabiele tint per naam (geen hashValue: die verschilt per start).
        let sum = bank.displayName.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let hue = Double(sum % 360) / 360
        return AnyShapeStyle(LinearGradient(colors: [Color(hue: hue, saturation: 0.75, brightness: 0.72),
                                                     Color(hue: hue, saturation: 0.85, brightness: 0.52)],
                                            startPoint: .top, endPoint: .bottom))
    }
}

// MARK: - Uploadkaart

/// Eerste lijstkaart: uitleg + de enige "Bestand kiezen"-knop (of de voortgang tijdens uploaden).
/// Gewone lijstrij, zodat rand, hoekradius en inzet gelijk zijn aan de secties eronder.
struct ActualUploadCard: View {
    let uploading: (name: String, progress: Double)?
    let pick: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "tray.and.arrow.up.fill")
                .font(.title.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 64, height: 64)
                .background(Color.accentColor.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Bankexport uploaden")
                    .font(.title3.weight(.semibold))
                Text("Kies een bankexport (.xls of .csv). De bank wordt automatisch herkend en Actual importeert hem binnen een halve minuut.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let uploading {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(uploading.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(uploading.progress < 1 ? "\(Int((uploading.progress * 100).rounded()))%" : "Verwerken…")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    .font(.footnote)
                    if uploading.progress < 1 {
                        ProgressView(value: max(0.04, uploading.progress))
                    } else {
                        ProgressView(value: 1).opacity(0.6)
                    }
                }
                .padding(.top, 2)
                .animation(.smooth, value: uploading.progress)
            } else {
                Button(action: pick) {
                    Label("Bestand kiezen", systemImage: "doc.badge.plus")
                        .font(.headline)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .accessibilityIdentifier("actual-pick")
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}

// MARK: - Rij in "Recente uploads"

struct ActualUploadRow: View {
    let upload: ActualUpload

    var body: some View {
        HStack(spacing: 12) {
            ActualBankIcon(bank: ActualBank(displayName: upload.bank))
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(upload.filename)
                        .font(.body)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    Text(ActualFormat.short(upload.date))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    statusIndicator
                    Text(upload.summary.isEmpty ? upload.badgeLabel : upload.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(upload.filename), \(upload.badgeLabel)")
        .accessibilityValue("\(ActualFormat.when(upload.date)), \(upload.summary)")
    }

    /// Klein statussymbool vóór de samenvatting (zoals Mail/Bestanden) i.p.v. een pil die de tekst wegdrukt.
    @ViewBuilder private var statusIndicator: some View {
        if upload.status.isBusy {
            ProgressView().controlSize(.mini)
        } else {
            Image(systemName: upload.badgeKind.systemImage)
                .font(.footnote)
                .foregroundStyle(upload.badgeKind.color)
        }
    }
}

// MARK: - Bevestigen (gedeeld bestand)

struct ActualConfirmUploadSheet: View {
    let incoming: ActualIncoming
    let upload: (ActualBank?) -> Void
    let cancel: () -> Void


    private var detection: ActualBankDetection { incoming.file.detection }
    private var tooBig: Bool { incoming.file.data.count > ActualFile.maxSize }

    private var canUpload: Bool {
        guard !tooBig else { return false }
        switch detection {
        case .auto: return true
        case .bad: return false
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ActualFileHeader(name: incoming.file.name, size: incoming.file.data.count, bank: shownBank)
                }

                switch detection {
                case .auto:
                    Section {
                        LabeledContent("Bank", value: "Automatisch herkennen")
                    } footer: {
                        Text("De bank wordt bij het uploaden herkend (lukt dat niet, dan kies je hem zelf). Actual importeert hem binnen een halve minuut; daarna deelt Claude in wat de vaste regels niet herkennen.")
                    }
                case .bad:
                    Section {
                        Label("Dit lijkt geen bankexport (.xls of .csv).", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                if tooBig {
                    Section {
                        Label("Dit bestand is groter dan 20 MB.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Naar Actual")
            .navigationBarTitleDisplayMode(.inline)
            .sheetToolbar(cancel: cancel, confirm: { upload(chosenBankForUpload) }, confirmDisabled: !canUpload)
        }
        .presentationDetents([.large])
    }

    private var shownBank: ActualBank? { nil }

    /// De fleet-API herkent de bank zelf; bij twijfel volgt de bankkeuze (`need_bank`).
    private var chosenBankForUpload: ActualBank? { nil }
}

/// Kop van een bestand in een sheet: icoon (bank of document), naam, type en grootte.
struct ActualFileHeader: View {
    let name: String
    let size: Int
    let bank: ActualBank?

    var body: some View {
        HStack(spacing: 14) {
            ActualBankIcon(bank: bank, size: 48, placeholderSymbol: "doc.text.fill")
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.headline)
                    .lineLimit(2)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let ext = (name as NSString).pathExtension.uppercased()
        let kind = ext.isEmpty ? "Bestand" : "\(ext)-bestand"
        return "\(kind) · \(size.formattedBytes)"
    }
}

/// Selecteerbare bankrij (icoon + naam + vinkje), zoals een keuzelijst in Instellingen.
struct ActualBankChoiceRow: View {
    let bank: ActualBank
    var selected = false
    var showsChevron = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ActualBankIcon(bank: bank, size: 30)
                Text(bank.displayName)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                } else if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityIdentifier("bank-\(bank.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Bankkeuze (fleet-API antwoordde `need_bank`)

struct ActualBankChoiceSheet: View {
    let file: ActualFile
    let choose: (ActualBank) -> Void
    let cancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ActualFileHeader(name: file.name, size: file.data.count, bank: nil)
                }
                Section {
                    ForEach(ActualBank.allCases) { bank in
                        ActualBankChoiceRow(bank: bank, showsChevron: true) {
                            Haptics.selection()
                            choose(bank)
                        }
                    }
                } footer: {
                    Text("Ik kon niet met zekerheid herkennen van welke bank dit bestand komt. Kies de bank om het opnieuw te uploaden.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Welke bank is dit?")
            .navigationBarTitleDisplayMode(.inline)
            .sheetToolbar(cancel: cancel)
        }
        .presentationDetents([.large])
    }
}

// MARK: - Melding

/// Korte melding onderaan (zoals de toast op het web), verdwijnt na 3,5 s.
struct ActualToastOverlay: View {
    @Binding var toast: ActualToast?

    var body: some View {
        ZStack {
            if let toast {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: toast.kind.systemImage).foregroundStyle(toast.kind.color)
                    Text(toast.text)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(3)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { withAnimation(.smooth) { self.toast = nil } }
                .accessibilityAddTraits(.isStaticText)
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(3.5))
                    guard !Task.isCancelled else { return }
                    withAnimation(.smooth) { if self.toast?.id == toast.id { self.toast = nil } }
                }
            }
        }
        .animation(.spring(duration: 0.35), value: toast)
    }
}
