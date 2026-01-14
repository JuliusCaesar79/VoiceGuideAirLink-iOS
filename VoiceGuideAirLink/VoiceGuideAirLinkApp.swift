//
//  VoiceGuideAirLinkApp.swift
//  VoiceGuideAirLink
//
//  Created by administrator on 09/01/2026.
//

import SwiftUI

@main
struct VoiceGuideAirLinkApp: App {
    @StateObject private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(router)
        }
    }
}
