import Foundation

/// Picks what deserves the screen right now.
///
/// The rule is simple and matches how you'd actually want it to behave: a live
/// match beats everything; otherwise show the most recent finished thing; if
/// there is nothing at all, fall back to the clock.
public struct ScoreboardService {

    public var competitions: [Competition]
    public var includeF1: Bool
    private let espn = ESPNFeed()
    private let f1 = F1Feed()

    public init(competitions: [Competition], includeF1: Bool = true) {
        self.competitions = competitions
        self.includeF1 = includeF1
    }

    /// Every card worth showing, best first.
    public func cards() async -> [Card] {
        var live: [Card] = []
        var recent: [Card] = []

        await withTaskGroup(of: [Match].self) { group in
            for competition in competitions {
                group.addTask {
                    // One competition failing must not take the rest down with it.
                    (try? await espn.fetch(competition)) ?? []
                }
            }
            for await matches in group {
                for match in matches {
                    if match.isLive {
                        live.append(.match(match))
                    } else if case .finished = match.state {
                        recent.append(.match(match))
                    }
                }
            }
        }

        if includeF1, let race = try? await f1.lastRace() {
            recent.append(.race(race))
        }

        if !live.isEmpty { return live }
        if !recent.isEmpty { return Array(recent.prefix(6)) }

        let fallback = Idle(headline: "NOTHING ON", subtitle: "no live matches")
        // nextEvent() is optional twice over: the call can throw, and it can
        // legitimately return nil out of season.
        let next = (try? await f1.nextEvent()) ?? nil
        return [.idle(next ?? fallback)]
    }
}
