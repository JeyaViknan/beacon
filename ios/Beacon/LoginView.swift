import SwiftUI

struct LoginView: View {
    @Environment(Session.self) private var session
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            // The app icon as Icon Composer renders it (scripts/gen_icons.py), already masked.
            Image(.mark)
                .resizable()
                .frame(width: 104, height: 104)
                .accessibilityHidden(true)
            Text("Beacon")
                .font(.largeTitle.bold())
                .padding(.top, 20)
            Text("Uptime for everything you've shipped.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 4)

            SecureField("Password", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .focused($focused)
                .onSubmit { Task { await logIn() } }
                .padding(.horizontal, 20)
                .frame(height: 52)
                .background(Color(.secondarySystemGroupedBackground), in: .capsule)
                .padding(.top, 36)

            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
            }

            Button {
                Task { await logIn() }
            } label: {
                Text(busy ? "Logging In…" : "Log In")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .disabled(busy || password.isEmpty)
            .padding(.top, 16)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 24)
        .background(Color(.systemGroupedBackground))
        .onAppear { focused = true }
        .sensoryFeedback(.error, trigger: error)
    }

    private func logIn() async {
        guard !password.isEmpty, !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await session.logIn(password: password)
        } catch let e as APIError where e.status == 401 {
            error = "Wrong password. After 5 wrong tries, login locks for 15 minutes."
        } catch {
            self.error = error.localizedDescription
        }
    }
}
