import SwiftUI

/// The sign-in page. You only see it once: the other apps on this phone then sign in by themselves.
struct SignInView: View {
    let app: String
    let line: String
    let go: (String, String) async throws -> Void
    let create: (String, String, String) async throws -> Void
    @Environment(\.pal) private var pal
    @State private var new = false
    @State private var name = ""
    @State private var email = ""
    @State private var pass = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focus: Int?

    var body: some View {
        ZStack(alignment: .topLeading) {
            pal.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(new ? "New here" : app).face(.number(72)).padding(.leading, -3)
                    Text(new ? "No email to confirm." : line).face(.lead).foregroundStyle(pal.dim).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        if new { field("First name", $name, 0).textContentType(.givenName) }
                        field("Email", $email, 1).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                        SecureField("", text: $pass, prompt: Text(new ? "Pick a password" : "Password").foregroundStyle(pal.faint))
                            .textContentType(new ? .newPassword : .password)
                            .focused($focus, equals: 2).submitLabel(.go).onSubmit(run)
                            .face(.lead).frame(minHeight: 56)
                    }
                    .padding(.top, 54)
                    if let problem { Text(problem).face(.body).foregroundStyle(pal.ink).padding(.top, 8).fixedSize(horizontal: false, vertical: true) }
                    Button(action: run) { if busy { ProgressView().tint(pal.bg) } else { Text(new ? "Make my account" : "Sign in") } }
                        .buttonStyle(MainButton()).disabled(busy || email.isEmpty || pass.isEmpty || (new && name.isEmpty))
                        .padding(.top, 26)
                    Button(new ? "I have an account" : "I’m new") { withAnimation(Look.quick) { new.toggle(); problem = nil } }
                        .face(.body, .medium).foregroundStyle(pal.dim).frame(maxWidth: .infinity, minHeight: 56)
                }
                // with the keyboard up everything moves higher, so it never hides the button
                .padding(.horizontal, Look.side).padding(.top, focus == nil ? 90 : 30)
                .animation(Look.quick, value: focus == nil)
            }
            .scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(pal.ink)
        .onChange(of: name + email + pass) { if problem != nil { withAnimation(Look.quick) { problem = nil } } }
    }

    private func field(_ t: String, _ v: Binding<String>, _ i: Int) -> some View {
        TextField("", text: v, prompt: Text(t).foregroundStyle(pal.faint))
            .autocorrectionDisabled().focused($focus, equals: i).submitLabel(.next).onSubmit { focus = i + 1 }
            .face(.lead).frame(minHeight: 56)
    }
    private func run() {
        guard !busy, !email.isEmpty, !pass.isEmpty else { return }
        focus = nil; busy = true; problem = nil
        Task {
            do { if new { try await create(name, email, pass) } else { try await go(email.trimmingCharacters(in: .whitespaces), pass) } }
            catch { problem = error.localizedDescription }
            busy = false
        }
    }
}
