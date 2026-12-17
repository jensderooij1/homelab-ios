import SwiftUI

/// Laadtoestand van asynchrone data. Bewaart oude data bij een mislukte verversing (`stale`).
///
///     @State private var state: Loadable<[Host]> = .idle
///     func load() async {
///         state.beginLoading()
///         do { state = .loaded(try await api.get("/api/fleet/hosts")) }
///         catch { state.fail(error) }
///     }
///     var body: some View {
///         LoadableView(state, retry: load) { hosts in List(hosts) { … } }
///             .task { await load() }
///             .refreshable { await load() }
///     }
enum Loadable<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(Error, stale: Value?)

    /// Actuele of laatst bekende data.
    var value: Value? {
        switch self {
        case .loaded(let v): v
        case .failed(_, let stale): stale
        default: nil
        }
    }

    var error: Error? {
        if case .failed(let e, _) = self { return e }
        return nil
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    /// Naar `.loading`, behalve als er al data is (dan blijft die zichtbaar tijdens verversen).
    mutating func beginLoading() {
        if value == nil { self = .loading }
    }

    /// Zet de fout, met behoud van bestaande data. Annuleringen (bijv. pull-to-refresh
    /// die wegvalt) worden genegeerd.
    mutating func fail(_ error: Error) {
        if error is CancellationError { if case .loading = self { self = .idle }; return }
        self = .failed(error, stale: value)
    }
}

/// Toont spinner / foutscherm / inhoud bij een `Loadable`. Bij een fout met oude data
/// staat de inhoud er nog, met een `ErrorBanner` erboven.
struct LoadableView<Value, Content: View>: View {
    let state: Loadable<Value>
    var retry: (() async -> Void)?
    @ViewBuilder var content: (Value) -> Content

    init(_ state: Loadable<Value>, retry: (() async -> Void)? = nil,
         @ViewBuilder content: @escaping (Value) -> Content) {
        self.state = state
        self.retry = retry
        self.content = content
    }

    var body: some View {
        if let value = state.value {
            content(value)
                .safeAreaInset(edge: .top) {
                    if let error = state.error {
                        ErrorBanner(error, retry: retry).padding(.vertical, 4)
                    }
                }
        } else if let error = state.error {
            EmptyStateView("Laden mislukt", systemImage: "wifi.exclamationmark",
                           message: error.localizedDescription,
                           actionTitle: retry == nil ? nil : "Opnieuw proberen",
                           action: retry.map { r -> () -> Void in { Task { await r() } } })
        } else {
            LoadingView()
        }
    }
}
