//
//  F1Feed.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Formula 1 results and the next race.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// Formula 1 results.
///
/// Two sources, because neither alone is enough:
///
/// - **Ergast** (via the jolpi.ca mirror, since Ergast itself was retired) has
///   proper classifications: position, driver, constructor, gap. It is only
///   updated after a session finishes.
/// - **ESPN** knows the *schedule* — what session is next and when — which is
///   what you want on the screen between races.
public struct F1Feed {

    public var session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// The most recent race classification.
    public func lastRace(topN: Int = 3) async throws -> Race {
        let url = URL(string: "https://api.jolpi.ca/ergast/f1/current/last/results.json")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SportsError.badResponse(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(ErgastResults.self, from: data)
        guard let race = decoded.MRData.RaceTable.Races.first else {
            throw SportsError.noData("F1 results")
        }

        let positions = race.Results.prefix(topN).map { result -> RacePosition in
            let gap: String
            if let time = result.Time?.time {
                // The winner gets an absolute time, everyone else a gap.
                gap = result.position == "1" ? time : time
            } else {
                gap = result.status.uppercased().contains("FINISH") ? "—" : result.status.uppercased()
            }
            return RacePosition(
                position: Int(result.position) ?? 0,
                driver: result.Driver.familyName.uppercased(),
                team: result.Constructor.name,
                gap: gap
            )
        }

        return Race(name: race.raceName.uppercased(), status: "FINAL", positions: Array(positions))
    }

    /// The next race weekend, for the idle card.
    public func nextEvent() async throws -> Idle? {
        let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/racing/f1/scoreboard")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
                         forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: request)
        let decoded = try JSONDecoder().decode(ESPNRacing.self, from: data)
        guard let event = decoded.events.first else { return nil }
        let when = event.date.flatMap(ESPNFeed.parseDate).map(ESPNFeed.formatKickoff) ?? ""
        return Idle(headline: event.name.uppercased(), subtitle: when)
    }

    // MARK: - Wire shapes

    struct ErgastResults: Decodable {
        let MRData: MRData
        struct MRData: Decodable { let RaceTable: RaceTable }
        struct RaceTable: Decodable { let Races: [RaceEntry] }
        struct RaceEntry: Decodable {
            let raceName: String
            let Results: [Result]
        }
        struct Result: Decodable {
            let position: String
            let status: String
            let Driver: Driver
            let Constructor: Constructor
            let Time: TimeEntry?
        }
        struct Driver: Decodable { let familyName: String }
        struct Constructor: Decodable { let name: String }
        struct TimeEntry: Decodable { let time: String }
    }

    struct ESPNRacing: Decodable {
        let events: [Event]
        struct Event: Decodable {
            let name: String
            let date: String?
        }
    }
}
