import SwiftUI
import UIKit

private enum VinylPalette {
    static let stops: [Color] = [
        Color(red: 43.0 / 255.0, green: 27.0 / 255.0, blue: 74.0 / 255.0),
        Color(red: 138.0 / 255.0, green: 47.0 / 255.0, blue: 94.0 / 255.0),
        Color(red: 232.0 / 255.0, green: 85.0 / 255.0, blue: 74.0 / 255.0),
        Color(red: 1.0, green: 180.0 / 255.0, blue: 94.0 / 255.0)
    ]
}

struct WelcomeView: View {
    @StateObject private var carbyne = CarbyneBridge.shared
    @StateObject private var auth = SupabaseAuth.shared
    @State private var revealProgress: CGFloat = 0
    @State private var controlsVisible = false
    @State private var typedTagline = ""
    @State private var activeScreen: AuthSheet?

    private let tagline = "Your soon favorite music app"

    var body: some View {
        Group {
            if auth.isSignedIn {
                SignedInView()
                    .environmentObject(auth)
                    .transition(.move(edge: .trailing))
            } else if let screen = activeScreen {
                AuthEntryView(mode: screen) {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        activeScreen = nil
                    }
                }
                .environmentObject(auth)
                .preferredColorScheme(.dark)
                .transition(.move(edge: .trailing))
            } else {
                welcomeScreen
                    .transition(.move(edge: .leading))
            }
        }
    }

    private var welcomeScreen: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            GeometryReader { geometry in
                let featherHeight = geometry.size.height * 0.40
                let solidHeight = max(0, geometry.size.height * revealProgress - featherHeight)

                LinearGradient(
                    gradient: Gradient(colors: VinylPalette.stops),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: geometry.size.width, height: geometry.size.height)
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [.clear, .black],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: featherHeight)

                        Rectangle()
                            .fill(Color.black)
                            .frame(height: solidHeight)
                    }
                    .frame(width: geometry.size.width)
                    .frame(height: featherHeight + solidHeight, alignment: .bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .opacity(revealProgress > 0 ? 1 : 0)
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(spacing: 38) {
                    Text(typedTagline)
                        .font(.custom("PlusJakartaSans-Bold", size: 36))
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .foregroundColor(.white)
                        .frame(maxWidth: 350, minHeight: 92)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(tagline)

                    VStack(spacing: 12) {
                        if carbyne.isAvailable {
                            Button {
                                carbyne.continueWithCarbyne()
                            } label: {
                                HStack(spacing: 11) {
                                    Image(systemName: "person.crop.circle.fill")
                                        .font(.system(size: 27, weight: .regular))
                                        .foregroundColor(.white.opacity(0.9))
                                    Text("Continue with Carbyne")
                                        .font(.custom("PlusJakartaSans-SemiBold", size: 15))
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 56)
                                .background(.white.opacity(0.12))
                                .overlay(Capsule().stroke(.white.opacity(0.3), lineWidth: 1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        HStack(spacing: 10) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.28)) { activeScreen = .signUp }
                            } label: {
                                Text("Sign up")
                                    .font(.custom("PlusJakartaSans-SemiBold", size: 15))
                                    .foregroundColor(Color(red: 0.16, green: 0.10, blue: 0.25))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 54)
                                    .background(Color.white)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                withAnimation(.easeInOut(duration: 0.28)) { activeScreen = .logIn }
                            } label: {
                                Text("Log In")
                                    .font(.custom("PlusJakartaSans-SemiBold", size: 15))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 54)
                                    .background(.white.opacity(0.12))
                                    .overlay(Capsule().stroke(.white.opacity(0.45), lineWidth: 1))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .opacity(controlsVisible ? 1 : 0)
                .offset(y: controlsVisible ? 0 : 12)

                Spacer(minLength: 46)
            }
        }
        .statusBarHidden()
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                withAnimation(.easeInOut(duration: 2.4)) {
                    revealProgress = 1
                }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
                withAnimation(.easeOut(duration: 0.55)) {
                    controlsVisible = true
                }
                typeTagline()
            }
            carbyne.refreshAvailability()
        }

    }

    private func typeTagline() {
        guard typedTagline.isEmpty else { return }
        Task { @MainActor in
            let haptics = UIImpactFeedbackGenerator(style: .soft)
            for character in tagline {
                typedTagline.append(character)
                if character != " " {
                    haptics.prepare()
                    haptics.impactOccurred(intensity: 0.35)
                }
                try? await Task.sleep(nanoseconds: 48_000_000)
            }
        }
    }
}

private enum AuthSheet: String, Identifiable {
    case signUp
    case logIn
    var id: String { rawValue }
}

private struct AuthEntryView: View {
    let mode: AuthSheet
    let onBack: () -> Void
    @EnvironmentObject private var auth: SupabaseAuth
    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var message: String?
    @State private var isError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(.white.opacity(0.10))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.bottom, 10)

            Text(mode == .signUp ? "Create your account" : "Welcome back")
                .font(.custom("PlusJakartaSans-Bold", size: 27))
                .foregroundColor(.white)

            TextField("Email", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(16)
                .background(.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 14))

            SecureField("Password", text: $password)
                .textContentType(mode == .signUp ? .newPassword : .password)
                .padding(16)
                .background(.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 14))

            if let message {
                Text(message)
                    .font(.custom("PlusJakartaSans-Regular", size: 13))
                    .foregroundColor(isError ? .red.opacity(0.9) : .white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                submit()
            } label: {
                HStack {
                    if isSubmitting { ProgressView().tint(.black) }
                    Text(mode == .signUp ? "Create account" : "Log In")
                        .font(.custom("PlusJakartaSans-SemiBold", size: 15))
                }
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Color.white)
                .clipShape(Capsule())
            }
            .disabled(isSubmitting || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
            .opacity(isSubmitting ? 0.65 : 1)

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.08, green: 0.06, blue: 0.12).ignoresSafeArea())
        .statusBarHidden()
    }

    private func submit() {
        guard !isSubmitting else { return }
        isSubmitting = true
        message = nil
        isError = false
        Task {
            do {
                let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
                if mode == .signUp {
                    let signedIn = try await auth.signUp(email: cleanEmail, password: password)
                    if signedIn {
                        onBack()
                    } else {
                        message = "Check your email to confirm your account, then log in."
                    }
                } else {
                    try await auth.signIn(email: cleanEmail, password: password)
                }
            } catch {
                isError = true
                message = error.localizedDescription
            }
            isSubmitting = false
        }
    }
}

private struct SignedInView: View {
    private let tabs: [(title: String, symbol: String)] = [
        ("Home", "house"),
        ("Search", "magnifyingglass"),
        ("Library", "music.note.list"),
        ("Create", "plus")
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            HStack(spacing: 0) {
                ForEach(tabs.indices, id: \.self) { index in
                    let tab = tabs[index]
                    Button {} label: {
                        VStack(spacing: 6) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 20, weight: .regular))
                                .frame(height: 23)
                            Text(tab.title)
                                .font(.custom("PlusJakartaSans-Medium", size: 11))
                        }
                        .foregroundColor(.white.opacity(0.78))
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 13)
            .padding(.bottom, 9)
            .background(Color.white.opacity(0.045))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.08, green: 0.06, blue: 0.12).ignoresSafeArea())
        .statusBarHidden()
    }
}
