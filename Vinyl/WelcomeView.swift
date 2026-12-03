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
    @State private var revealProgress: CGFloat = 0
    @State private var controlsVisible = false
    @State private var typedTagline = ""
    @State private var activeSheet: AuthSheet?

    private let tagline = "Your soon favorite music app"

    var body: some View {
        ZStack {
            // Full-bleed background; foreground controls remain inside the safe area.
            Color.black
                .ignoresSafeArea()

            GeometryReader { geometry in
                let revealedHeight = geometry.size.height * revealProgress
                let featherHeight = min(geometry.size.height * 0.25, revealedHeight)
                let solidHeight = max(0, revealedHeight - featherHeight)

                LinearGradient(
                    gradient: Gradient(colors: VinylPalette.stops),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: geometry.size.width, height: geometry.size.height)
                .mask {
                    // The gradient itself stays full-screen, so its first visible
                    // color is always the palette's actual top color. Only the
                    // moving reveal edge is feathered.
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
                    .frame(
                        height: revealedHeight,
                        alignment: .bottom
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(spacing: 24) {
                    Text(typedTagline)
                        .font(.custom("PlusJakartaSans-Bold", size: 30))
                        .multilineTextAlignment(.center)
                        .lineSpacing(1)
                        .foregroundColor(.white)
                        .frame(maxWidth: 340, minHeight: 76)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(tagline)

                    VStack(spacing: 12) {
                        if carbyne.isAvailable {
                            Button {
                                carbyne.continueWithCarbyne()
                            } label: {
                                HStack(spacing: 11) {
                                    // Carbyne can provide its real avatar through the
                                    // app-to-app handoff once that contract is added.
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
            // Leave the screen fully black briefly before the gradient begins.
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
