//
//  ScoreboardSettings.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Live-sport preferences, persisted.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import SportsKit

/// User choices, persisted in UserDefaults so the app comes back as you left it.
struct ScoreboardSettings: Codable, Equatable {
    var enabled = true
    var competitionIDs: Set<String> = ["eng.1", "ucl", "nfl", "nhl"]
    var includeF1 = true
    var teamFilter = ""
    /// Seconds between polls. Live sport does not move faster than this.
    var refreshSeconds = 45
    /// Dwell per card when several matches are live.
    var cardSeconds = 6
    /// Put the clock on the screen when there is nothing on.
    var idleClock = true
    /// Keep your own picture in the rotation alongside the scores, rather than
    /// letting the scores replace it.
    var includeMyPicture = false
    var syncClockHourly = true

    var competitions: [Competition] {
        Competition.all
            .filter { competitionIDs.contains($0.id) }
            .map { competition in
                var copy = competition
                if !teamFilter.trimmingCharacters(in: .whitespaces).isEmpty {
                    copy.team = teamFilter
                }
                return copy
            }
    }

    private static let key = "ajazz.settings"

    static func load() -> ScoreboardSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(ScoreboardSettings.self, from: data)
        else { return ScoreboardSettings() }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: ScoreboardSettings.key)
        }
    }
}
