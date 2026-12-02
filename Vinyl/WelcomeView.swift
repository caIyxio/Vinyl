import SwiftUI
import UIKit

private enum VinylPalette {
    static let stops: [Color] = [
        Color(red: 43 / 255, green: 27 / 255, blue: 74 / 255),
        Color(red: 138 / 255, green: 47 / 255, blue: 94 / 255),
        Color(red: 232 / 255, green: 85 / 255, blue: 74 / 255),
        Color(red: 1, green: 180 / 255, blue: 94 / 255)
    ]
}

struct WelcomeView: View {
    @StateObject private var carbyne = CarbyneBridge.shared
    @State private var revealProgress: CGFloat = 0
    @State private var controlsVisible = false
    @State private var typedTagline = ""
    @State private var activeSheet: AuthSheet?

    private let tagline = "your soon favorite music app"

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            LinearGradient(
                gradient: Gradient(colors: VinylPalette.stops),
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .mask(alignment: .bottom) {
                GeometryReader { geometry in
                    Rectangle()
                        .frame(height: geometry.size.height * revealProgress)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(spacing: 12) {
                    if carbyne.isAvailable {
                        Button {
                            carbyne.continueWithCarbyne()
                        } label: {
                            HStack(spacing: 11) {
                                // Carbyne can provide the real profile image once its
                                // app-side deep-link/avatar handoff is implemented.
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
                            activeSheet = .signUp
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
                            activeSheet = .logIn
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

                    Text(typedTagline)
                        .font(.custom("PlusJakartaSans-Regular", size: 14))
                        .foregroundColor(.white.opacity(0.88))
                        .frame(minHeight: 22)
                        .padding(.top, 5)
                        .accessibilityLabel(tagline)
                }
                .padding(.horizontal, 28)
                .opacity(controlsVisible ? 1 : 0)
                .offset(y: controlsVisible ? 0 : 12)

                Spacer(minLength: 46)
            }
        }
        .statusBarHidden()
        .onAppear {
            withAnimation(.easeInOut(duration: 1.55)) {
                revealProgress = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.easeOut(duration: 0.55)) {
                    controlsVisible = true
                }
                typeTagline()
            }
            carbyne.refreshAvailability()
        }
        .sheet(item: $activeSheet) { sheet in
            AuthEntryView(mode: sheet)
                .preferredColorScheme(.dark)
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
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 18) {
                Text(mode == .signUp ? "Create your account" : "Welcome back")
                    .font(.custom("PlusJakartaSans-SemiBold", size: 25))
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

                Text("Account authentication will connect to the shared Carbyne Supabase project.")
                    .font(.custom("PlusJakartaSans-Regular", size: 12))
                    .foregroundColor(.white.opacity(0.65))

                Spacer()
            }
            .padding(24)
            .background(Color(red: 0.08, green: 0.06, blue: 0.12).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { dismiss() }
                        .font(.custom("PlusJakartaSans-SemiBold", size: 14))
                }
            }
        }
    }
}
