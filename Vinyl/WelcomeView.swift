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
            } else if let screen = activeScreen {
                AuthEntryView(mode: screen) {
                    activeScreen = nil
                }
                .environmentObject(auth)
                .preferredColorScheme(.dark)
            } else {
                welcomeScreen
            }
        }
        .preferredColorScheme(.dark)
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
                                activeScreen = .signUp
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
                                activeScreen = .logIn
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
    @EnvironmentObject private var auth: SupabaseAuth
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    @StateObject private var player = LocalAudioPlayer()
    @Namespace private var artworkNamespace
    @State private var sidebarProgress: CGFloat = 0
    @State private var sidebarDragStartProgress: CGFloat = 0
    @State private var isDraggingSidebar = false
    @State private var activeSidebarPage: SidebarPage?

    private var isSidebarOpen: Bool { sidebarProgress > 0.5 }

    private let background = Color(red: 0.08, green: 0.06, blue: 0.12)

    var body: some View {
        GeometryReader { geometry in
            let sidebarWidth = geometry.size.width * 0.70
            ZStack(alignment: .leading) {
                TabView(selection: $selectedTab) {
                    tabRoot(sidebarWidth: sidebarWidth, topInset: geometry.safeAreaInsets.top)
                        .tabItem { Label("Home", systemImage: "house") }
                        .tag(0)

                    tabRoot(sidebarWidth: sidebarWidth, topInset: geometry.safeAreaInsets.top)
                        .tabItem { Label("Search", systemImage: "magnifyingglass") }
                        .tag(1)

                    LocalLibraryHomeView(
                        safeAreaTop: geometry.safeAreaInsets.top,
                        player: player,
                        artworkNamespace: artworkNamespace
                    )
                        .tabItem { Label("Library", systemImage: "music.note.list") }
                        .tag(2)

                    tabRoot(sidebarWidth: sidebarWidth, topInset: geometry.safeAreaInsets.top)
                        .tabItem { Label("Create", systemImage: "plus") }
                        .tag(3)
                }
                .tint(.white)
                .background(background.ignoresSafeArea())
                .ignoresSafeArea(.container, edges: .all)
                .offset(x: sidebarWidth * 0.42 * sidebarProgress)
                .overlay {
                    if sidebarProgress > 0.001 {
                        Color.black
                            .opacity(0.38 * sidebarProgress)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                closeSidebar()
                            }
                    }
                }

                GlobalVinylPlayerOverlay(
                    player: player,
                    artworkNamespace: artworkNamespace,
                    safeAreaTop: max(geometry.safeAreaInsets.top, 58),
                    bottomInset: geometry.safeAreaInsets.bottom
                )
                .zIndex(1)

                AccountSidebarView(
                    width: sidebarWidth,
                    safeAreaInsets: geometry.safeAreaInsets,
                    onSelect: { page in
                        if page == .logOut {
                            closeSidebar()
                            Task { await auth.signOut() }
                        } else {
                            if page == .switchAccounts { closeSidebar() }
                            activeSidebarPage = page
                        }
                    }
                )
                .frame(width: sidebarWidth, height: geometry.size.height)
                .offset(x: -sidebarWidth * (1 - sidebarProgress))
                .zIndex(2)

                // Keep drawer gestures off the TabView so its tab bar remains tappable.
                // Keep this edge hit-area mounted; removing it mid-drag can
                // invalidate SwiftUI's active gesture graph on iOS.
                Color.clear
                    .frame(width: 28)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .allowsHitTesting(sidebarProgress < 0.001)
                    .gesture(
                        DragGesture(minimumDistance: 12, coordinateSpace: .local)
                            .onChanged { value in
                                guard sidebarProgress < 0.001 || isDraggingSidebar,
                                      value.translation.width > 0,
                                      abs(value.translation.width) > abs(value.translation.height) else { return }
                                if !isDraggingSidebar {
                                    isDraggingSidebar = true
                                    sidebarDragStartProgress = 0
                                }
                                guard sidebarWidth > 0 else { return }
                                sidebarProgress = min(max(
                                    sidebarDragStartProgress + value.translation.width / sidebarWidth,
                                    0
                                ), 1)
                            }
                            .onEnded { value in
                                guard isDraggingSidebar else { return }
                                isDraggingSidebar = false
                                guard sidebarWidth > 0 else {
                                    sidebarProgress = 0
                                    return
                                }
                                let projectedProgress = min(max(
                                    sidebarDragStartProgress + value.predictedEndTranslation.width / sidebarWidth,
                                    0
                                ), 1)
                                withAnimation(.spring(response: 0.48, dampingFraction: 0.90)) {
                                    sidebarProgress = projectedProgress > 0.5 ? 1 : 0
                                }
                            }
                    )
                    .zIndex(3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background.ignoresSafeArea())
            .ignoresSafeArea(.container, edges: .all)
            .sheet(item: $activeSidebarPage) { page in
                SidebarDetailView(page: page)
                    .preferredColorScheme(.dark)
            }
        }
        .ignoresSafeArea(.container, edges: .all)
        .background(background.ignoresSafeArea())
        .environment(\.font, .custom("PlusJakartaSans-Regular", size: 14))
        .onAppear {
            UITabBar.appearance().isTranslucent = false
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(red: 0.08, green: 0.06, blue: 0.12, alpha: 1)
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance

            let navigationAppearance = UINavigationBarAppearance()
            navigationAppearance.configureWithTransparentBackground()
            navigationAppearance.titleTextAttributes = [.font: UIFont(name: "PlusJakartaSans-SemiBold", size: 17) ?? .systemFont(ofSize: 17, weight: .semibold), .foregroundColor: UIColor.white]
            navigationAppearance.largeTitleTextAttributes = [.font: UIFont(name: "PlusJakartaSans-SemiBold", size: 17) ?? .systemFont(ofSize: 17, weight: .semibold), .foregroundColor: UIColor.white]
            UINavigationBar.appearance().standardAppearance = navigationAppearance
            UINavigationBar.appearance().scrollEdgeAppearance = navigationAppearance
            UINavigationBar.appearance().compactAppearance = navigationAppearance

            let navigationFont = UIFont(name: "PlusJakartaSans-SemiBold", size: 17) ?? .systemFont(ofSize: 17, weight: .semibold)
            UINavigationBar.appearance().titleTextAttributes = [.font: navigationFont, .foregroundColor: UIColor.white]
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: navigationFont, .foregroundColor: UIColor.white]

            let tabFont = UIFont(name: "PlusJakartaSans-Regular", size: 10) ?? .systemFont(ofSize: 10)
            UITabBarItem.appearance().setTitleTextAttributes([.font: tabFont], for: .normal)
            UITabBarItem.appearance().setTitleTextAttributes([.font: tabFont], for: .selected)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await auth.refreshCarbyneProfile()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    private func tabRoot(sidebarWidth: CGFloat, topInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    openSidebar(sidebarWidth: sidebarWidth)
                } label: {
                    profileAvatar
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open account sidebar")

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background.ignoresSafeArea())
    }

    private func openSidebar(sidebarWidth: CGFloat) {
        guard !isSidebarOpen else { return }
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.prepare()
        haptic.impactOccurred()
        withAnimation(.spring(response: 0.48, dampingFraction: 0.90)) {
            sidebarProgress = 1
        }
    }

    private func closeSidebar() {
        guard isSidebarOpen else { return }
        withAnimation(.spring(response: 0.48, dampingFraction: 0.90)) {
            sidebarProgress = 0
        }
    }

    @ViewBuilder
    private var profileAvatar: some View {
        if let url = auth.avatarURL {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                avatarFallback
            }
        } else {
            avatarFallback
        }
    }

    private var avatarFallback: some View {
        Image(systemName: "person.crop.circle.fill")
            .resizable()
            .scaledToFit()
            .foregroundColor(.white.opacity(0.82))
            .padding(2)
    }
}

private enum SidebarPage: String, Identifiable {
    case settings = "Settings & Privacy"
    case moreInfo = "More info"
    case notifications = "Notifications"
    case terms = "Terms Of Service"
    case privacy = "Privacy Policy"
    case account = "Account"
    case switchAccounts = "Switch accounts"
    case logOut = "Log out"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .settings: return "gearshape"
        case .moreInfo: return "info.circle"
        case .notifications: return "bell"
        case .terms: return "doc.text"
        case .privacy: return "hand.raised"
        case .account: return "person.crop.circle"
        case .switchAccounts: return "person.2"
        case .logOut: return "rectangle.portrait.and.arrow.right"
        }
    }
}

private struct SidebarRightCorners: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = min(radius, min(rect.width, rect.height) / 2)
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: 0))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: r), control: CGPoint(x: rect.maxX, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: 0, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct AccountSidebarView: View {
    let width: CGFloat
    let safeAreaInsets: EdgeInsets
    let onSelect: (SidebarPage) -> Void
    @EnvironmentObject private var auth: SupabaseAuth

    private let background = Color(red: 0.08, green: 0.06, blue: 0.12)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            accountCard
                .padding(.top, max(safeAreaInsets.top, 47) + 14)
                .padding(.bottom, 18)

            Button {
                onSelect(.switchAccounts)
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: "person.2")
                        .font(.system(size: 17, weight: .regular))
                        .frame(width: 22)
                    Text("Switch accounts")
                        .font(.custom("PlusJakartaSans-SemiBold", size: 13))
                    Spacer()
                }
                .foregroundColor(.white.opacity(0.88))
                .padding(.horizontal, 10)
                .frame(height: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 1)
                .padding(.top, 4)
                .padding(.bottom, 18)

            VStack(spacing: 5) {
                ForEach([SidebarPage.settings, .moreInfo, .notifications, .terms, .privacy, .account]) { page in
                    sidebarButton(page)
                }
            }

            Spacer(minLength: 24)

            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 1)
                .padding(.bottom, 12)

            sidebarButton(.logOut, destructive: true)
                .padding(.bottom, safeAreaInsets.bottom + 28)
        }
        .padding(.horizontal, 18)
        .frame(minWidth: width, idealWidth: width, maxWidth: width, maxHeight: .infinity, alignment: .topLeading)
        .background(background.ignoresSafeArea())
        .clipShape(SidebarRightCorners(radius: 24))
    }

    private var accountCard: some View {
        HStack(spacing: 12) {
            Group {
                if let url = auth.avatarURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        accountAvatarFallback
                    }
                } else {
                    accountAvatarFallback
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(auth.displayName?.isEmpty == false ? auth.displayName! : (auth.email?.components(separatedBy: "@").first ?? "Vinyl account"))
                    .font(.custom("PlusJakartaSans-SemiBold", size: 14))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(auth.carbyneUsername.map { username in "@\(username)" } ?? "Carbyne")
                    .font(.custom("PlusJakartaSans-Regular", size: 12))
                    .foregroundColor(.white.opacity(0.58))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.075))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var accountAvatarFallback: some View {
        Image(systemName: "person.crop.circle.fill")
            .resizable()
            .scaledToFit()
            .foregroundColor(.white.opacity(0.82))
            .padding(2)
    }

    private func sidebarButton(_ page: SidebarPage, destructive: Bool = false) -> some View {
        Button {
            onSelect(page)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: page.icon)
                    .font(.system(size: 17, weight: .regular))
                    .frame(width: 22)
                Text(page.rawValue)
                    .font(.custom("PlusJakartaSans-SemiBold", size: 13))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundColor(destructive ? Color.red.opacity(0.9) : .white.opacity(0.88))
            .padding(.horizontal, 10)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SidebarDetailView: View {
    let page: SidebarPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if page == .switchAccounts {
                AccountSwitcherView()
            } else {
                NavigationView {
                    ZStack {
                        Color(red: 0.08, green: 0.06, blue: 0.12).ignoresSafeArea()
                        Text(detailText)
                            .font(.custom("PlusJakartaSans-Regular", size: 14))
                            .foregroundColor(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                            .padding(28)
                    }
                    .navigationTitle(page.rawValue)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Done") { dismiss() }
                                .font(.custom("PlusJakartaSans-SemiBold", size: 14))
                        }
                    }
                }
            }
        }
        .environment(\.font, .custom("PlusJakartaSans-Regular", size: 14))
    }

    private var detailText: String {
        switch page {
        case .settings: return "Settings and privacy controls will appear here."
        case .moreInfo: return "More information about Vinyl will appear here."
        case .notifications: return "Your notification preferences will appear here."
        case .terms: return "The Terms of Service will appear here."
        case .privacy: return "The Privacy Policy will appear here."
        case .account: return "Your account details will appear here."
        case .switchAccounts: return ""
        case .logOut: return ""
        }
    }
}

private struct AccountSwitcherView: View {
    @EnvironmentObject private var auth: SupabaseAuth
    @Environment(\.dismiss) private var dismiss
    @State private var isSwitching = false
    @State private var errorMessage: String?

    private let background = Color(red: 0.08, green: 0.06, blue: 0.12)

    var body: some View {
        NavigationView {
            ZStack {
                background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(auth.savedAccounts) { account in
                            accountRow(account)
                        }

                        if auth.savedAccounts.isEmpty {
                            Text("No saved accounts on this device.")
                                .font(.custom("PlusJakartaSans-Regular", size: 13))
                                .foregroundColor(.white.opacity(0.55))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.custom("PlusJakartaSans-Regular", size: 12))
                                .foregroundColor(.red.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        }

                        Button {
                            auth.prepareToAddAccount()
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "plus")
                                    .font(.system(size: 16, weight: .semibold))
                                    .frame(width: 42, height: 42)
                                    .background(.white.opacity(0.09))
                                    .clipShape(Circle())
                                Text("Add account")
                                    .font(.custom("PlusJakartaSans-SemiBold", size: 14))
                                Spacer()
                            }
                            .foregroundColor(.white)
                            .padding(12)
                            .background(.white.opacity(0.055))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSwitching)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Switch accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.custom("PlusJakartaSans-SemiBold", size: 14))
                }
            }
            .overlay {
                if isSwitching {
                    ProgressView("Switching account…")
                        .font(.custom("PlusJakartaSans-Regular", size: 13))
                        .padding(18)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private func accountRow(_ account: SupabaseAuth.SavedAccount) -> some View {
        Button {
            guard account.id != auth.activeAccountID, !isSwitching else { return }
            isSwitching = true
            errorMessage = nil
            Task {
                do {
                    try await auth.switchAccount(to: account.id)
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                }
                isSwitching = false
            }
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let url = account.avatarURL {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            accountFallback
                        }
                    } else {
                        accountFallback
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 4) {
                    Text(account.email?.components(separatedBy: "@").first ?? "Vinyl account")
                        .font(.custom("PlusJakartaSans-SemiBold", size: 14))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(account.email ?? "Saved on this device")
                        .font(.custom("PlusJakartaSans-Regular", size: 12))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if account.id == auth.activeAccountID {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundColor(.white)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.38))
                }
            }
            .padding(12)
            .background(.white.opacity(account.id == auth.activeAccountID ? 0.11 : 0.055))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSwitching || account.id == auth.activeAccountID)
    }

    private var accountFallback: some View {
        Image(systemName: "person.crop.circle.fill")
            .resizable()
            .scaledToFit()
            .foregroundColor(.white.opacity(0.78))
            .padding(2)
    }
}
