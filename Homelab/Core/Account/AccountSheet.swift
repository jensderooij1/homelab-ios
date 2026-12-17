import SwiftUI

/// Accountvenster: ingelogde gebruiker, versie, webversie en uitloggen.
struct AccountSheet: View {
    @Environment(AuthManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (build \(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(initials: auth.user?.initials ?? "", size: 60)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(auth.user?.displayName ?? "Onbekend")
                                .font(.title3.weight(.semibold))
                            if let user = auth.user {
                                Text(user.email ?? user.username)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                } footer: {
                    Text("Ingelogd via \(AppConfig.ssoName).")
                }

                Section("App") {
                    LabeledContent("Versie", value: version)
                    Link(destination: AppConfig.webURL) {
                        HStack {
                            Label {
                                Text("Open webversie").foregroundStyle(Color.primary)
                            } icon: {
                                Image(systemName: "safari")
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color(.tertiaryLabel))
                        }
                    }
                }

                Section {
                    Button("Uitloggen", role: .destructive) {
                        confirmLogout = true
                    }
                    .frame(maxWidth: .infinity)
                    .confirmationDialog("Uitloggen?", isPresented: $confirmLogout, titleVisibility: .visible) {
                        Button("Uitloggen", role: .destructive) {
                            Task {
                                dismiss()
                                await auth.signOut()
                            }
                        }
                    } message: {
                        Text("Je moet daarna opnieuw inloggen met \(AppConfig.ssoName).")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Sluiten", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}
