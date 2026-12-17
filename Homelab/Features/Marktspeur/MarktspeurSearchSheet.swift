import SwiftUI

/// Nieuwe zoekopdracht of bewerken (opdracht, naam, locatie, zoektijden, mail, actief, verwijderen).
struct MSSearchSheet: View {
    let search: MSSearch?
    let settings: MSSettings?
    var onSaved: (MSSearch?) -> Void
    var onDeleted: (() -> Void)?

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    @State private var brief = ""
    @State private var name = ""
    @State private var zipCode = ""
    @State private var times: [String] = ["08:15", "13:15", "19:15"]
    @State private var newTime = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var emailTo = ""
    @State private var emailMode = "off"
    @State private var active = true
    @State private var saving = false
    @State private var confirmDiscard = false
    @State private var confirmDelete = false
    @State private var toast: MSToast?
    @FocusState private var briefFocused: Bool

    init(search: MSSearch?, settings: MSSettings?, onSaved: @escaping (MSSearch?) -> Void, onDeleted: (() -> Void)? = nil) {
        self.search = search
        self.settings = settings
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        if let s = search {
            _brief = State(initialValue: s.brief)
            _name = State(initialValue: s.name)
            _zipCode = State(initialValue: s.zipCode)
            _times = State(initialValue: s.schedule)
            _emailTo = State(initialValue: s.emailTo)
            _emailMode = State(initialValue: s.emailMode)
            _active = State(initialValue: s.active)
        }
    }

    private var isEdit: Bool { search != nil }
    private var dirty: Bool { brief.trimmingCharacters(in: .whitespacesAndNewlines) != (search?.brief ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    static let modes: [(String, String)] = [("off", "Uit"), ("changes", "Bij wijzigingen"), ("every", "Na elke analyse")]
    static func mailModeTitle(_ m: String) -> String { modes.first { $0.0 == m }?.1 ?? m }

    private var mailHint: String {
        let txt = [
            "off": "Er wordt niets gemaild.",
            "changes": "Mail zodra de top verandert: een nieuwe #1, een nieuwe advertentie of een andere volgorde.",
            "every": "Mail na elke analyse, ook als de top gelijk bleef.",
        ][emailMode] ?? ""
        if let st = settings, st.mailConfigured { return "\(txt) Afzender: \(st.smtpFrom)." }
        return "\(txt) Stel eerst e-mail in bij Instellingen."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Beschrijf het product, je harde eisen (prijs, afstand, staat) en waarop je wilt rangschikken.",
                              text: $brief, axis: .vertical)
                        .lineLimit(6...20)
                        .focused($briefFocused)
                    if !isEdit {
                        Button("Gebruik het tv-voorbeeld", systemImage: "text.badge.plus") {
                            brief = Self.example
                            if name.isEmpty { name = "Televisie" }
                            Haptics.tap()
                        }
                    }
                } header: {
                    Text("Wat zoek je?")
                } footer: {
                    Text(isEdit ? "Als je de opdracht wijzigt, maakt Claude bij de volgende ronde een nieuw zoekplan."
                                : "Hoe specifieker, hoe beter de rangschikking.")
                }

                Section {
                    LabeledContent("Naam") {
                        TextField("Naam", text: $name, prompt: Text("bedenkt Claude zelf"))
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Postcode") {
                        TextField("Postcode", text: $zipCode,
                                  prompt: Text(settings?.zipCode.isEmpty == false ? settings!.zipCode : "1234AB"))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    }
                } footer: {
                    Text("Laat dit veld leeg om de standaardwaarde uit Instellingen te gebruiken.")
                }

                Section {
                    ForEach(times, id: \.self) { t in
                        Label(t, systemImage: "clock").monospacedDigit()
                    }
                    .onDelete { times.remove(atOffsets: $0) }
                    HStack {
                        DatePicker("Tijd toevoegen", selection: $newTime, displayedComponents: .hourAndMinute)
                        Button("Voeg toe", systemImage: "plus.circle.fill") { addTime() }
                            .labelStyle(.iconOnly)
                            .font(.title3)
                            .buttonStyle(.borderless)
                    }
                } header: {
                    Text("Zoektijden per dag")
                } footer: {
                    Text("Marktplaats doorzoeken gebeurt zonder Claude. Claude komt alleen in actie als er nieuwe advertenties zijn, zodat je abonnementslimiet gespaard blijft.")
                }

                Section {
                    LabeledContent("Naar") {
                        TextField("Naar", text: $emailTo, prompt: Text(verbatim: "naam@example.com, …"))
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Picker("Rapport mailen", selection: $emailMode) {
                        ForEach(Self.modes, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Rapport mailen")
                } footer: {
                    Text(mailHint)
                }

                if isEdit {
                    Section {
                        Toggle("Actief", isOn: $active)
                    }
                    Section {
                        Button("Verwijder zoekopdracht", role: .destructive) { confirmDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(isEdit ? "Zoekopdracht bewerken" : "Nieuwe zoekopdracht")
            .navigationBarTitleDisplayMode(.inline)
            .sheetToolbar(cancel: cancel, confirm: { Task { await save() } }, confirmDisabled: saving)
            .disabled(saving)
            .overlay { if saving { ProgressView().controlSize(.large) } }
            .interactiveDismissDisabled(dirty || saving)
            .confirmationDialog("Wijzigingen verwerpen?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Verwerp", role: .destructive) { dismiss() }
            }
            .confirmationDialog("“\(search?.displayName ?? "")” en alle resultaten verwijderen?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Verwijder", role: .destructive) { Task { await delete() } }
            }
            .onAppear { if !isEdit { briefFocused = true } }
            .msToast($toast)
        }
    }

    private func cancel() {
        if dirty { confirmDiscard = true } else { dismiss() }
    }

    private func addTime() {
        let c = Calendar.current.dateComponents([.hour, .minute], from: newTime)
        let t = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        if !times.contains(t) {
            withAnimation { times.append(t); times.sort() }
            Haptics.tap()
        }
    }

    private func save() async {
        let b = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        guard b.count >= 10 else { toast = MSToast(text: "Beschrijf wat je zoekt (minstens een zin).", isError: true); return }
        let mail = emailTo.trimmingCharacters(in: .whitespaces)
        if emailMode != "off" && mail.isEmpty {
            toast = MSToast(text: "Vul minstens één e-mailadres in, of zet mailen uit.", isError: true); return
        }
        var body: [String: JSONValue] = [
            "brief": .string(b),
            "name": .string(name.trimmingCharacters(in: .whitespaces)),
            "postcode": .string(zipCode.trimmingCharacters(in: .whitespaces)),
            "schedule": .array(times.map { .string($0) }),
            "email_to": .string(mail),
            "email_mode": .string(emailMode),
        ]
        if isEdit { body["active"] = .bool(active) }
        saving = true
        defer { saving = false }
        do {
            let res: JSONValue
            if let s = search {
                res = try await api.send(.patch, "/api/searches/\(s.id)", body: JSONValue.object(body))
            } else {
                res = try await api.send(.post, "/api/searches", body: JSONValue.object(body))
            }
            Haptics.success()
            onSaved(MSSearch(res))
            dismiss()
        } catch {
            toast = .error(error)
        }
    }

    private func delete() async {
        guard let s = search else { return }
        do {
            try await api.perform(.delete, "/api/searches/\(s.id)")
            Haptics.success()
            dismiss()
            onDeleted?()
        } catch { toast = .error(error) }
    }

    static let example = """
    Zoek een televisie voor mijn woonkamer.

    Harde eisen
    - 55 inch of groter, 4K (geen Full HD)
    - Maximaal €250 vraagprijs; "Bieden" of "T.e.a.b." mag als het realistisch onder €250 kan (vermeld dat)
    - Maximaal 50 km vanaf mijn woonplaats
    - Werkend: sla "defect", "voor onderdelen", "strepen", "geen beeld" en dergelijke over

    Rangschik op (belangrijkste eerst)
    1. Paneel: OLED > Mini-LED/goede QLED met local dimming > gewone LED
    2. Bouwjaar: hoe nieuwer hoe beter, liefst 2019+
    3. Gaming (spelcomputer): native 100/120 Hz, HDMI 2.1, VRR, ALLM
    4. HDR: Dolby Vision / HDR10 met voldoende helderheid
    5. HDMI ARC of eARC is verplicht (receiver)
    6. Staat, compleetheid, prijs t.o.v. marktwaarde
    7. Bezorging mogelijk, verkoper met lange historie, recente advertentie

    Let op rode vlaggen: inbranding bij OLED, te mooi om waar te zijn, alleen vooraf betalen, ontbrekend modelnummer.
    """
}

// MARK: - Zoekplan aanpassen

struct MSPlanSheet: View {
    let searchID: Int
    var onSaved: () -> Void

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var plan: MSPlan
    @State private var maxPrice: String
    @State private var minPrice: String
    @State private var distance: String
    @State private var newQuery = ""
    @State private var newExclude = ""
    @State private var saving = false
    @State private var toast: MSToast?

    init(searchID: Int, plan: MSPlan, onSaved: @escaping () -> Void) {
        self.searchID = searchID
        self.onSaved = onSaved
        _plan = State(initialValue: plan)
        func fmt(_ d: Double?) -> String {
            guard let d else { return "" }
            return d.rounded() == d ? String(Int(d)) : String(d)
        }
        _maxPrice = State(initialValue: fmt(plan.maxPrice))
        _minPrice = State(initialValue: fmt(plan.minPrice))
        _distance = State(initialValue: plan.distanceKm.map(String.init) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Zoektermen") {
                    ForEach(plan.queries, id: \.self) { Text($0) }
                        .onDelete { plan.queries.remove(atOffsets: $0) }
                    adder(text: $newQuery, placeholder: "Nieuwe zoekterm") {
                        let v = newQuery.trimmingCharacters(in: .whitespaces)
                        if !v.isEmpty && !plan.queries.contains(v) { plan.queries.append(v) }
                        newQuery = ""
                    }
                }
                Section {
                    ForEach(plan.excludeTerms, id: \.self) { Text($0) }
                        .onDelete { plan.excludeTerms.remove(atOffsets: $0) }
                    adder(text: $newExclude, placeholder: "woord") {
                        let v = newExclude.trimmingCharacters(in: .whitespaces).lowercased()
                        if !v.isEmpty && !plan.excludeTerms.contains(v) { plan.excludeTerms.append(v) }
                        newExclude = ""
                    }
                } header: {
                    Text("Titels overslaan met")
                } footer: {
                    Text("Advertenties met deze woorden in de titel ziet Claude niet.")
                }
                Section("Filters") {
                    numberField("Max. prijs filter (€)", text: $maxPrice, decimal: true)
                    numberField("Min. prijs filter (€)", text: $minPrice, decimal: true)
                    numberField("Afstand (km)", text: $distance, decimal: false)
                    Stepper("Aantal in top: \(plan.topN)", value: $plan.topN, in: 1...15)
                    Toggle("Ook zakelijke verkopers", isOn: $plan.includeBusiness)
                }
            }
            .navigationTitle("Zoekplan")
            .navigationBarTitleDisplayMode(.inline)
            .sheetToolbar(cancel: { dismiss() }, confirm: { Task { await save() } }, confirmDisabled: saving)
            .msToast($toast)
        }
    }

    private func adder(text: Binding<String>, placeholder: String, add: @escaping () -> Void) -> some View {
        HStack {
            TextField(placeholder, text: text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit(add)
            Button("Voeg toe", systemImage: "plus.circle.fill", action: { withAnimation { add() } })
                .labelStyle(.iconOnly)
                .font(.title3)
                .buttonStyle(.borderless)
                .disabled(text.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func numberField(_ label: String, text: Binding<String>, decimal: Bool) -> some View {
        LabeledContent(label) {
            TextField("geen", text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
        }
    }

    private func parse(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        guard !plan.queries.isEmpty else {
            toast = MSToast(text: "Minstens één zoekterm nodig.", isError: true); return
        }
        var p = plan
        p.maxPrice = parse(maxPrice)
        p.minPrice = parse(minPrice)
        p.distanceKm = parse(distance).map { Int($0) }
        saving = true
        defer { saving = false }
        do {
            let _: JSONValue = try await api.send(.patch, "/api/searches/\(searchID)", body: JSONValue.object(["plan": p.json]))
            Haptics.success()
            onSaved()
            dismiss()
        } catch { toast = .error(error) }
    }
}

