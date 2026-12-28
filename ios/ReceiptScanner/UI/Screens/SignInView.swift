import SwiftUI

struct SignInView: View {
    @EnvironmentObject private var app: AppModel

    private enum Field {
        case email, password
    }

    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image(systemName: "doc.text")
                    .font(.system(size: 52, weight: .light))
                    .padding(.top, 72)
                Text("Receipt Scanner")
                    .font(.title.weight(.bold))
                    .padding(.top, 14)
                Text("Sign in to your receipts")
                    .font(.callout)
                    .foregroundStyle(Theme.inkMuted)
                    .padding(.top, 6)

                VStack(alignment: .leading, spacing: 6) {
                    Text("EMAIL").font(.footnote).foregroundStyle(Theme.inkMuted)
                    TextField("", text: $email, prompt: Text("name@example.com"))
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .email)
                        .onSubmit { focus = .password }
                        .modifier(BoxedField())

                    Text("PASSWORD").font(.footnote).foregroundStyle(Theme.inkMuted).padding(.top, 10)
                    SecureField("", text: $password, prompt: Text("Password"))
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focus, equals: .password)
                        .onSubmit(signIn)
                        .modifier(BoxedField())
                }
                .padding(.top, 36)

                if let error {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                }

                Button(action: signIn) {
                    if busy {
                        ProgressView().tint(Theme.onAction)
                    } else {
                        Text("Sign in")
                    }
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(busy)
                .padding(.top, 24)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 28)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground)
    }

    private func signIn() {
        guard !busy else { return }
        guard !email.isBlank, !password.isEmpty else {
            error = "Enter your email and password"
            return
        }
        busy = true
        error = nil
        Task {
            do {
                try await app.signIn(email: email.trimmed, password: password)
            } catch let failure as HTTPError where failure.status == 400 {
                error = "That email and password don't match"
            } catch let failure {
                error = userMessage(for: failure)
            }
            busy = false
        }
    }
}

/// The outlined text box used on the sign-in and export screens.
struct BoxedField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.body)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule, lineWidth: 1))
    }
}
