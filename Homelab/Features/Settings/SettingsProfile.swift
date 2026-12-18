import SwiftUI
import UIKit

/// Bovenste sectie van Instellingen: grote avatar, naam, gebruikersnaam en "Wijzig foto"
/// (fotobibliotheek of camera, met vierkante uitsnede → rond getoond; foto verwijderen).
struct SettingsProfileSection: View {
    @Environment(AuthManager.self) private var auth
    @Environment(APIClient.self) private var api

    @State private var picker: UIImagePickerController.SourceType?
    @State private var busy = false
    @State private var error: String?
    @State private var confirmRemove = false

    private var hasPhoto: Bool { ProfileStore.shared.avatarURL != nil }
    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        Section {
            VStack(spacing: 10) {
                ZStack {
                    MyAvatar(size: 96)
                    if busy {
                        Circle().fill(.black.opacity(0.35)).frame(width: 96, height: 96)
                        ProgressView().tint(.white)
                    }
                }
                .padding(.bottom, 2)

                VStack(spacing: 2) {
                    Text(auth.user?.displayName ?? "Onbekend")
                        .font(.title2.weight(.bold))
                    if let user = auth.user {
                        Text(user.email ?? user.username)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .combine)

                Menu {
                    Button("Kies foto", systemImage: "photo.on.rectangle") { picker = .photoLibrary }
                    if cameraAvailable {
                        Button("Maak foto", systemImage: "camera") { picker = .camera }
                    }
                    if hasPhoto {
                        Divider()
                        Button("Verwijder foto", systemImage: "trash", role: .destructive) { confirmRemove = true }
                    }
                } label: {
                    Text(hasPhoto ? "Wijzig foto" : "Voeg foto toe")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("settings-photo")

                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
        }
        .fullScreenCover(item: Binding(get: { picker.map(PickerSource.init) }, set: { picker = $0?.type })) { src in
            ImagePicker(sourceType: src.type) { image in
                picker = nil
                if let image { Task { await upload(image) } }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("Profielfoto verwijderen?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Verwijder foto", role: .destructive) { Task { await remove() } }
        } message: {
            Text("Je initialen komen er weer voor in de plaats.")
        }
    }

    private func upload(_ image: UIImage) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await ProfileStore.shared.upload(image, username: auth.user?.username ?? "me", api: api)
            Haptics.success()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            self.error = error.localizedDescription
        }
    }

    private func remove() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await ProfileStore.shared.remove(api)
            Haptics.success()
        } catch is CancellationError {
        } catch {
            Haptics.error()
            self.error = error.localizedDescription
        }
    }
}

private struct PickerSource: Identifiable {
    let type: UIImagePickerController.SourceType
    var id: Int { type.rawValue }
}

/// Systeemkiezer voor de fotobibliotheek of de camera, met de standaard vierkante uitsnede
/// ("Verplaats en schaal"). Geeft de uitsnede terug, of `nil` bij annuleren.
private struct ImagePicker: UIViewControllerRepresentable {
    let sourceType: UIImagePickerController.SourceType
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = sourceType
        c.allowsEditing = true
        if sourceType == .camera { c.cameraDevice = .front }
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish((info[.editedImage] ?? info[.originalImage]) as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
