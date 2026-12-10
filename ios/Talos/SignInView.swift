import SwiftUI
import TalosCore

struct SignInView: View {
    let isCurrent: () -> Bool
    let onSuccess: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage("club.server") private var server = "https://talos.stormlabs.cloud"
    @State private var email = ""
    @State private var password = ""
    @State private var submission: Task<Void, Never>?
    @State private var error: LocalizedStringKey?

    var body: some View {
        Form {
            Section("signIn.credentials") {
                TextField("signIn.server", text: $server)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("signIn.email", text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("signIn.password", text: $password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(submit)
            }
            if let error { Text(error).foregroundStyle(.red) }
            Button("profile.signIn", action: submit)
                .disabled(submission != nil || email.isEmpty || password.isEmpty)
                .accessibilityIdentifier("sign-in-submit")
            if submission != nil { ProgressView() }
        }
        .navigationTitle("profile.signIn")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.cancel") {
                    submission?.cancel()
                    dismiss()
                }
            }
        }
        .interactiveDismissDisabled(submission != nil)
        .onDisappear {
            submission?.cancel()
            password = ""
        }
    }

    private func submit() {
        guard submission == nil, !email.isEmpty, !password.isEmpty else { return }
        error = nil
        submission = Task {
            defer { submission = nil }
            do {
                try await account.signIn(server: server, email: email, password: password, isCurrent: isCurrent)
                onSuccess()
                dismiss()
            } catch ClubError.invalidServer {
                self.error = "signIn.invalidServer"
            } catch ClubError.http(401) {
                self.error = "signIn.invalidCredentials"
            } catch ClubError.http(429) {
                self.error = "signIn.rateLimited"
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { self.error = "signIn.failed" }
            }
        }
    }
}
