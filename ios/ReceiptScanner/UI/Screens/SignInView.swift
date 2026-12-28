import SwiftUI

/// Sign in, or create an account. One screen with two modes, so switching keeps the email typed.
struct SignInView: View {
    @EnvironmentObject private var app: AppModel

    private enum Mode {
        case signIn, create
    }

    private enum Field {
        case email, password, confirm
    }

    @State private var mode = Mode.signIn
    @State private var email = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var busy = false
    @State private var error: String?
    /// Good news, such as "check your email", shown where an error would be.
    @State private var notice: String?
    @FocusState private var focus: Field?

    private var creating: Bool { mode == .create }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                LogoMark(size: 132)
                    .padding(.top, 48)
                Text("SlipHappens")
                    .font(.title.weight(.bold))
                Text(creating ? "Create your account" : "Sign in to your receipts")
                    .font(.callout)
                    .foregroundStyle(Theme.onGroundMuted)
                    .padding(.top, 6)

                fields
                    .padding(.top, 36)

                if let error {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                } else if let notice {
                    Text(notice)
                        .font(.subheadline)
                        .foregroundStyle(Theme.link)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                }

                Button(action: submit) {
                    if busy {
                        ProgressView().tint(Theme.onAction)
                    } else {
                        Text(creating ? "Create account" : "Sign in")
                    }
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(busy)
                .padding(.top, 24)

                Button(action: switchMode) {
                    Text(creating ? "I already have an account" : "Create an account")
                        .font(.body)
                        .foregroundStyle(Theme.link)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(busy)
                .padding(.top, 8)
            }
            .foregroundStyle(Theme.onGround)
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 6) {
            caption("EMAIL")
            TextField("", text: $email, prompt: Text("name@example.com"))
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .modifier(BoxedField())

            caption("PASSWORD").padding(.top, 10)
            SecureField("", text: $password, prompt: Text(creating ? "At least 8 characters" : "Password"))
                .textContentType(creating ? .newPassword : .password)
                .submitLabel(creating ? .next : .go)
                .focused($focus, equals: .password)
                .onSubmit {
                    if creating {
                        focus = .confirm
                    } else {
                        submit()
                    }
                }
                .modifier(BoxedField())

            if creating {
                caption("PASSWORD AGAIN").padding(.top, 10)
                SecureField("", text: $confirm, prompt: Text("Type it once more"))
                    .textContentType(.newPassword)
                    .submitLabel(.go)
                    .focused($focus, equals: .confirm)
                    .onSubmit(submit)
                    .modifier(BoxedField())
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.onGroundMuted)
    }

    private func switchMode() {
        mode = creating ? .signIn : .create
        password = ""
        confirm = ""
        error = nil
        notice = nil
    }

    private func submit() {
        guard !busy else { return }
        notice = nil
        let address = email.trimmed
        guard !address.isEmpty, !password.isEmpty else {
            error = "Enter your email and password"
            return
        }
        let wasCreating = creating
        if wasCreating {
            guard address.contains("@"), address.contains(".") else {
                error = "That doesn't look like an email address"
                return
            }
            guard password.count >= 8 else {
                error = "Use a password of at least 8 characters"
                return
            }
            guard password == confirm else {
                error = "The two passwords don't match"
                return
            }
        }
        busy = true
        error = nil
        Task {
            do {
                if wasCreating {
                    let signedIn = try await app.signUp(email: address, password: password)
                    if !signedIn {
                        // The account exists but the email has to be confirmed before it can be used.
                        mode = .signIn
                        password = ""
                        confirm = ""
                        notice = "Check your email for a link to confirm your account, then sign in."
                    }
                } else {
                    try await app.signIn(email: address, password: password)
                }
            } catch let failure as HTTPError {
                error = message(for: failure, creating: wasCreating)
            } catch let failure {
                error = userMessage(for: failure)
            }
            busy = false
        }
    }

    private func message(for failure: HTTPError, creating: Bool) -> String {
        // 429 is the server's rate limit on sign-in and account creation attempts.
        if failure.status == 429 { return failure.userMessage }
        if creating {
            let said = (failure.serverMessage ?? "").lowercased()
            if said.contains("already") {
                return "There's already an account with that email. Sign in instead."
            }
            return failure.userMessage
        }
        return failure.status == 400 ? "That email and password don't match" : failure.userMessage
    }
}

/// The outlined text box used on the sign-in and export screens.
struct BoxedField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.body)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.onGroundRule, lineWidth: 1))
    }
}
