import SwiftUI

/// Inlogscherm: app-icoon, korte uitleg en de knop "Inloggen met <SSO>".
struct LoginView: View {
    @Environment(AuthManager.self) private var auth

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.blue.opacity(0.28), Color(.systemBackground)],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer()
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: .blue.opacity(0.35), radius: 18, y: 8)
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text("Homelab")
                        .font(.largeTitle.bold())
                    Text("Log in met je \(AppConfig.ssoName)-account om je servers, Actual, Marktspeur en gebruikers te beheren. Met een passkey gaat dat in één tik.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                Spacer()

                VStack(spacing: 14) {
                    if let error = auth.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    Button {
                        Task { await auth.signIn() }
                    } label: {
                        HStack(spacing: 10) {
                            if auth.isSigningIn {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "person.badge.key.fill")
                            }
                            Text("Inloggen met \(AppConfig.ssoName)")
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(auth.isSigningIn)
                    .padding(.horizontal, 32)
                }
                .padding(.bottom, 36)
            }
            .frame(maxWidth: 520)
        }
    }
}
