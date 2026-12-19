import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Group {
            if app.demo && UserDefaults.standard.bool(forKey: "debugLock") { LockPreview() }
            else if (app.signedIn || app.demo) && app.setupOpen { SetupFlow() }
            else if app.signedIn || app.demo { MainView() }
            else { LoginView() }
        }
        .task { await app.wake() }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var tab = UserDefaults.standard.integer(forKey: "tab")
    var body: some View {
        @Bindable var app = app
        NavigationStack {
            ZStack(alignment: .bottom) {
                pal.bg.ignoresSafeArea()
                Group {
                    switch tab {
                    case 1: WeekView()
                    case 2: BodyView()
                    case 3: FriendsView()
                    default: TodayView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onReceive(NotificationCenter.default.publisher(for: .tickShowWeek)) { _ in tab = 1 }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 8) {
                        UndoBar()
                        MainBar(tab: $tab) { app.addOpen = true }
                    }
                    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: app.undo?.id)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $app.youOpen) { YouView() }
        }
        .sheet(isPresented: $app.addOpen) {
            AddSheet().environment(app).environment(\.pal, pal).tickSheet(pal)
        }
        .task {
            // for testing: launch with -page you|add
            guard app.demo, let s = UserDefaults.standard.string(forKey: "page") else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if s == "you" { app.youOpen = true } else if s == "add" { app.addOpen = true }
        }
    }
}

/// Swipe back still works with the bar hidden (the You page has its own back arrow).
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}

struct LoginView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var creating = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String? = nil
    @FocusState private var focus: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TickShape()
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                    .frame(width: 64, height: 64)
                    .padding(.top, 40)
                Text(creating ? "Make your account." : "Your day,\nsorted.")
                    .font(.syne(48)).tracking(-1.6)
                    .foregroundStyle(pal.ink)
                    .padding(.top, 18)
                Text(creating ? "Takes a minute. No email to confirm." : "Sign in with the same account as the website.")
                    .font(.geist(16)).foregroundStyle(pal.sub)
                    .padding(.top, 10)

                VStack(spacing: 0) {
                    if creating { field("Your first name", text: $name, tag: 0, content: .givenName) }
                    field("Email", text: $email, tag: 1, content: .emailAddress, keyboard: .emailAddress)
                    secure
                }
                .padding(.top, 28)

                if let message {
                    Text(message).font(.geist(15)).foregroundStyle(Palette.accent).padding(.top, 14)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 20) {
                    BigLinkButton(title: busy ? (creating ? "Making it" : "Signing in") : (creating ? "Create account" : "Sign in")) { go() }
                        .disabled(busy)
                    if busy { ProgressView().tint(pal.sub) }
                }
                .padding(.top, 22)

                SmallLink(title: creating ? "I already have an account" : "New here? Make an account") {
                    withAnimation(.easeOut(duration: 0.2)) { creating.toggle(); message = nil }
                }
                .padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(pal.bg.ignoresSafeArea())
    }

    private func field(_ label: String, text: Binding<String>, tag: Int, content: UITextContentType, keyboard: UIKeyboardType = .default) -> some View {
        TextField("", text: text, prompt: Text(label).foregroundStyle(pal.faint))
            .font(.geist(18))
            .foregroundStyle(pal.ink)
            .textContentType(content)
            .keyboardType(keyboard)
            .textInputAutocapitalization(tag == 0 ? .words : .never)
            .autocorrectionDisabled()
            .focused($focus, equals: tag)
            .submitLabel(.next)
            .onSubmit { focus = tag + 1 }
            .frame(minHeight: 54)
            .overlay(alignment: .bottom) { Rectangle().fill(focus == tag ? Palette.accent : pal.line).frame(height: focus == tag ? 2 : 1) }
    }

    private var secure: some View {
        SecureField("", text: $password, prompt: Text(creating ? "Pick a password (6+ characters)" : "Password").foregroundStyle(pal.faint))
            .font(.geist(18))
            .foregroundStyle(pal.ink)
            .textContentType(creating ? .newPassword : .password)
            .focused($focus, equals: 2)
            .submitLabel(.go)
            .onSubmit { go() }
            .frame(minHeight: 54)
            .overlay(alignment: .bottom) { Rectangle().fill(focus == 2 ? Palette.accent : pal.line).frame(height: focus == 2 ? 2 : 1) }
    }

    private func go() {
        let e = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard e.contains("@"), password.count >= 6 else { message = "Type your email and a password of 6 or more characters."; return }
        if creating && name.trimmingCharacters(in: .whitespaces).isEmpty { message = "Type your first name."; return }
        busy = true
        message = nil
        focus = nil
        Task {
            do {
                if creating { try await app.signUp(name: name.trimmingCharacters(in: .whitespaces), email: e, password: password) }
                else { try await app.signIn(email: e, password: password) }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                message = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            busy = false
        }
    }
}

import ActivityKit
/// Test only (-demo YES -debugLock YES): the lock-screen card as the running countdown has it.
struct LockPreview: View {
    @State private var states: [TripAttributes.ContentState] = []
    var body: some View {
        VStack(spacing: 16) {
            Text("Running countdowns: \(states.count)").font(.geist(15)).foregroundStyle(.gray)
            ForEach(states, id: \.self) { s in
                LockTripView(state: s)
                    .background(Color(hex: 0x0E0E10), in: RoundedRectangle(cornerRadius: 22))
                    .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(hex: 0x3B4A6B), Color(hex: 0x1B2233)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .task {
            for _ in 0..<10 {
                try? await Task.sleep(nanoseconds: 700_000_000)
                states = Activity<TripAttributes>.activities.map { $0.content.state }
            }
        }
    }
}
