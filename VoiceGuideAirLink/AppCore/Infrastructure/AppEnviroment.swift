import Foundation

enum AppEnvironment {
    // ✅ Produzione Railway
    static let baseURL: URL = URL(string: "https://voiceguide-airlink-backend-production.up.railway.app")!

    // Facoltativo: intestazione User-Agent
    static let userAgent: String = "VoiceGuideAirLink-iOS/0.1"
}

//  Environment.swift
//  VoiceGuideAirLink
//
//  Created by administrator on 09/01/2026.
//
