//
//  LatitudeCamApp.swift
//  LatitudeCam
//

import SwiftUI

@main
struct LatitudeCamApp: App {
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    // Temporary way in for testing on the Duo, until phase 6 replaces the launch flow.
    @AppStorage(Pref.viewfinderControls) private var viewfinderControls = "Top Plate"

    var body: some View {
        ZStack {
            Ink.base.ignoresSafeArea()

            switch app.screen {
            case .splash:     SplashScreen { app.finishSplash() }
            case .onboarding: OnboardingScreen()
            case .login:      LoginScreen()
            case .viewfinder:
                if viewfinderControls == "Waist Level" { WaistLevelScreen() } else { ViewfinderScreen() }
            case .filmSim:    FilmSimScreen()
            case .library:    LibraryScreen()
            case .edit:       EditScreen()
            case .review:     ReviewScreen()
            case .settings:   SettingsScreen()
            case .waistLevel: WaistLevelScreen()
            }
        }
    }
}
