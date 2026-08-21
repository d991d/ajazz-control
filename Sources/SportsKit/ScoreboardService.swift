//
//  ScoreboardService.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Gathering every feed in parallel.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// Picks what deserves the screen right now.
///
/// Four tiers, in the order you would actually want them: anything live beats
/// everything; then today's finished results; then the fixtures coming up; and
/// only when all of that is empty, the clock.
///
/// The upcoming tier matters more than it sounds. ESPN's scoreboard returns
/// **today only**, so without it a Friday in August — Premier League playing on
/// Saturday, Champions League not started, NHL out of season — shows nothing at
/// all, and the panel falls through to a clock while a full weekend of fixtures
/// sits one day away.
public struct ScoreboardService {

    public var competitions: [Competition]
    public var includeF1: Bool
    /// How far ahead to look for fixtures when nothing is on today.
    public var lookaheadDays: Int
    private let espn = ESPNFeed()
    private let f1 = F1Feed()

    public init(competitions: [Competition], includeF1: Bool = true,
                lookaheadDays: Int = 7) {
        self.competitions = competitions
        self.includeF1 = includeF1
        self.lookaheadDays = lookaheadDays
    }

    /// Every card worth showing, best first.
    public func cards() async -> [Card] {
        let today = await matches(dates: nil)

        var live: [Card] = []
        var recent: [Card] = []
        for match in today {
            if match.isLive {
                live.append(.match(match))
            } else if case .finished = match.state {
                recent.append(.match(match))
            }
        }

        if !live.isEmpty { return live }

        if includeF1, let race = try? await f1.lastRace() {
            recent.append(.race(race))
        }
        if !recent.isEmpty { return Array(recent.prefix(6)) }

        // Nothing today. Widen the window and show what is coming.
        if lookaheadDays > 0 {
            let window = ESPNFeed.window(days: lookaheadDays)
            let upcoming = await matches(dates: window)
                .compactMap { match -> (Date, Match)? in
                    guard case let .scheduled(date) = match.state, let date else { return nil }
                    return (date, match)
                }
                .filter { $0.0 > Date().addingTimeInterval(-3600) }
                .sorted { $0.0 < $1.0 }
                .prefix(4)
                .map { Card.match($0.1) }

            if !upcoming.isEmpty { return Array(upcoming) }
        }

        let fallback = Idle(headline: "NOTHING ON", subtitle: "no matches this week")
        // nextEvent() is optional twice over: the call can throw, and it can
        // legitimately return nil out of season.
        let next = (try? await f1.nextEvent()) ?? nil
        return [.idle(next ?? fallback)]
    }

    /// Fetch every selected competition at once. One failing must not take the
    /// rest down with it.
    private func matches(dates: String?) async -> [Match] {
        await withTaskGroup(of: [Match].self) { group in
            for competition in competitions {
                group.addTask {
                    (try? await espn.fetch(competition, dates: dates)) ?? []
                }
            }
            var all: [Match] = []
            for await matches in group { all.append(contentsOf: matches) }
            return all
        }
    }
}
