//
//  Models.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Cards, matches, races, and the competition list.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// One thing worth putting on a 240x135 screen.
public enum Card: Equatable {
    case match(Match)
    case race(Race)
    case idle(Idle)
}

public struct Side: Equatable {
    public let name: String
    /// Three or four letters — all that fits at a glance.
    public let abbreviation: String
    public let score: Int?

    public init(name: String, abbreviation: String, score: Int?) {
        self.name = name
        self.abbreviation = abbreviation
        self.score = score
    }
}

public struct Match: Equatable {
    public enum State: Equatable {
        case scheduled(Date?)
        case live(clock: String)
        case finished
    }

    public let league: String
    public let home: Side
    public let away: Side
    public let state: State
    /// Free text under the score: "45+2'", "FT", "Sat 15:00".
    public let detail: String

    public init(league: String, home: Side, away: Side, state: State, detail: String) {
        self.league = league
        self.home = home
        self.away = away
        self.state = state
        self.detail = detail
    }

    public var isLive: Bool { if case .live = state { return true }; return false }
}

public struct RacePosition: Equatable {
    public let position: Int
    public let driver: String
    public let team: String
    /// Gap to the leader, or "RET", or the winner's time.
    public let gap: String

    public init(position: Int, driver: String, team: String, gap: String) {
        self.position = position
        self.driver = driver
        self.team = team
        self.gap = gap
    }
}

public struct Race: Equatable {
    public let name: String
    /// "FINAL", "LAP 32/70", "QUALIFYING".
    public let status: String
    public let positions: [RacePosition]

    public init(name: String, status: String, positions: [RacePosition]) {
        self.name = name
        self.status = status
        self.positions = positions
    }
}

/// Shown when nothing is happening: the clock, and the next thing coming up.
public struct Idle: Equatable {
    public let headline: String
    public let subtitle: String

    public init(headline: String, subtitle: String) {
        self.headline = headline
        self.subtitle = subtitle
    }
}

/// A competition to follow. ESPN addresses everything as sport + league, so one
/// client covers football, NFL, NHL, tennis and MLS without special cases.
public struct Competition: Hashable, Codable {
    public let id: String
    public let display: String
    public let sport: String
    public let league: String
    /// Optional team filter, matched against name or abbreviation.
    public var team: String?

    public init(id: String, display: String, sport: String, league: String, team: String? = nil) {
        self.id = id
        self.display = display
        self.sport = sport
        self.league = league
        self.team = team
    }

    public static let premierLeague  = Competition(id: "eng.1",  display: "PREMIER LEAGUE", sport: "soccer", league: "eng.1")
    public static let championsLeague = Competition(id: "ucl",   display: "CHAMPIONS LG",   sport: "soccer", league: "uefa.champions")
    public static let europaLeague   = Competition(id: "uel",    display: "EUROPA LG",      sport: "soccer", league: "uefa.europa")
    public static let laLiga         = Competition(id: "esp.1",  display: "LA LIGA",        sport: "soccer", league: "esp.1")
    public static let serieA         = Competition(id: "ita.1",  display: "SERIE A",        sport: "soccer", league: "ita.1")
    public static let bundesliga     = Competition(id: "ger.1",  display: "BUNDESLIGA",     sport: "soccer", league: "ger.1")
    public static let ligue1         = Competition(id: "fra.1",  display: "LIGUE 1",        sport: "soccer", league: "fra.1")
    public static let mls            = Competition(id: "mls",    display: "MLS",            sport: "soccer", league: "usa.1")
    public static let nfl            = Competition(id: "nfl",    display: "NFL",            sport: "football", league: "nfl")
    public static let nhl            = Competition(id: "nhl",    display: "NHL",            sport: "hockey",  league: "nhl")
    public static let atp            = Competition(id: "atp",    display: "ATP",            sport: "tennis",  league: "atp")
    public static let wta            = Competition(id: "wta",    display: "WTA",            sport: "tennis",  league: "wta")

    public static let all: [Competition] = [
        .premierLeague, .championsLeague, .europaLeague, .laLiga, .serieA,
        .bundesliga, .ligue1, .mls, .nfl, .nhl, .atp, .wta,
    ]

    public static func named(_ id: String) -> Competition? {
        all.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }
}

public enum SportsError: Error, CustomStringConvertible {
    case badResponse(Int)
    case noData(String)

    public var description: String {
        switch self {
        case let .badResponse(code): return "the service returned HTTP \(code)"
        case let .noData(what): return "no data for \(what)"
        }
    }
}
