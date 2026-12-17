import SwiftUI

/// Actual-tab: bankexports (.xls / .csv) uploaden naar Actual Budget,
/// de recente uploads volgen (importer + "Claude deelt in…") en Claude-categorieën corrigeren.
///
/// Verwerkt ook `AppRouter.pendingUpload` (bestand gedeeld naar Homelab): bevestigingsscherm,
/// uploaden, daarna `pendingUpload = nil`.
struct ActualView: View {
    @Environment(APIClient.self) private var api
    @Environment(AuthManager.self) private var auth
    @Environment(AppRouter.self) private var router

    @State private var store = ActualStore()
    @State private var showImporter = false
    @State private var incoming: ActualIncoming?
    @State private var uploadingShared = false
    @State private var path: [Int] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ActualUploadCard(uploading: store.uploading) { showImporter = true }
                }

                uploadsSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Actual")
            .navigationDestination(for: Int.self) { id in
                ActualUploadDetailView(store: store, uploadID: id)
            }
            .accountToolbar()
            .refreshable { await store.load(api: api) }
            .task { await store.pollLoop(api: api) }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: ActualFile.contentTypes,
                          allowsMultipleSelection: true) { result in
                handlePicked(result)
            }
            .sheet(item: $incoming, onDismiss: {
                // Weggeveegd zonder uploaden: gedeeld bestand vergeten.
                if !uploadingShared { clearPending() }
            }) { item in
                ActualConfirmUploadSheet(incoming: item) { bank in
                    confirmShared(item, bank: bank)
                } cancel: {
                    incoming = nil
                }
            }
            .sheet(item: Binding(get: { store.needBank }, set: { if $0 == nil { cancelBankChoice() } })) { file in
                ActualBankChoiceSheet(file: file) { bank in
                    let files = store.takeBankChoice(bank)
                    if !files.isEmpty { Task { await store.upload(files, api: api, auth: auth) } }
                } cancel: {
                    cancelBankChoice()
                }
            }
        }
        // Op de stack zelf, zodat meldingen ook in het detailscherm zichtbaar zijn.
        .overlay(alignment: .bottom) { ActualToastOverlay(toast: $store.toast) }
        .onChange(of: router.pendingUpload, initial: true) { _, url in
            guard let url else { return }
            receiveShared(url)
        }
        .onChange(of: router.pendingLink, initial: true) { _, link in
            guard case .upload(let id)? = link else { return }
            router.pendingLink = nil
            path = [id]
        }
        #if DEBUG
        .task { simulateBankChoiceForDemo() }
        #endif
    }

    // MARK: - Recente uploads

    @ViewBuilder private var uploadsSection: some View {
        switch store.uploads {
        case .idle, .loading:
            Section("Recente uploads") {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            }
        case .failed(let error, stale: .none):
            Section("Recente uploads") {
                ErrorBanner(error) { await store.load(api: api) }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        default:
            uploadsList(store.uploads.value ?? [], error: store.uploads.error)
        }
    }

    @ViewBuilder private func uploadsList(_ list: [ActualUpload], error: Error?) -> some View {
        if let error {
            Section {
                ErrorBanner(error) { await store.load(api: api) }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        Section {
            if list.isEmpty {
                Text("Nog niets geüpload.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                ForEach(list.prefix(store.shown)) { upload in
                    NavigationLink(value: upload.id) {
                        ActualUploadRow(upload: upload)
                    }
                    .accessibilityIdentifier("upload-\(upload.id)")
                }
                if list.count > store.shown {
                    Button {
                        Haptics.tap()
                        withAnimation(.snappy) { store.shown += 10 }
                    } label: {
                        Text("Toon meer")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
        } header: {
            Text("Recente uploads")
        }
    }

    // MARK: - Bestanden

    private func handlePicked(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            store.show("Bestand openen mislukt: \(error.localizedDescription)", kind: .fail)
        case .success(let urls):
            var files: [ActualFile] = []
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    files.append(ActualFile(name: url.lastPathComponent, data: data))
                } else {
                    store.show("\(url.lastPathComponent) kon niet worden gelezen", kind: .fail)
                }
            }
            guard !files.isEmpty else { return }
            Task { await store.upload(files, api: api, auth: auth) }
        }
    }

    private func receiveShared(_ url: URL) {
        guard incoming?.url != url, !uploadingShared else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            store.show("\(url.lastPathComponent) kon niet worden gelezen", kind: .fail)
            clearPending()
            return
        }
        path = []
        incoming = ActualIncoming(url: url, file: ActualFile(name: url.lastPathComponent, data: data))
    }

    private func confirmShared(_ item: ActualIncoming, bank: ActualBank?) {
        var file = item.file
        file.bank = bank
        uploadingShared = true
        incoming = nil
        Task {
            await store.upload([file], api: api, auth: auth)
            uploadingShared = false
            clearPending()
        }
    }

    /// `pendingUpload` op nil, en de tijdelijke kopie opruimen.
    private func clearPending() {
        if let url = router.pendingUpload, url.isFileURL {
            let tmp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
            if url.resolvingSymlinksInPath().path.hasPrefix(tmp) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        router.pendingUpload = nil
    }

    #if DEBUG
    /// Demomodus (`-HomelabDemoBankChoice`): toont de bankkeuze-sheet alsof de fleet-API `need_bank` antwoordde.
    private func simulateBankChoiceForDemo() {
        guard DemoMode.isEnabled, ProcessInfo.processInfo.arguments.contains("-HomelabDemoBankChoice"),
              store.needBank == nil else { return }
        let csv = "\"Datum\";\"Bedrag\";\"Omschrijving\"\n\"2026-12-14\";\"-12,50\";\"Albert Heijn\"\n"
        store.needBank = ActualFile(name: "export-december.csv", data: Data(csv.utf8))
    }
    #endif

    private func cancelBankChoice() {
        guard store.needBank != nil else { return }
        let rest = store.takeBankChoice(nil)
        if !rest.isEmpty { Task { await store.upload(rest, api: api, auth: auth) } }
    }
}

/// Gedeeld bestand dat op bevestiging wacht.
struct ActualIncoming: Identifiable {
    var id: URL { url }
    let url: URL
    let file: ActualFile
}
