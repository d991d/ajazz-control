import Foundation

/// Reads ESPN's public scoreboard. No API key, no registration, and one URL
/// shape covers every sport we care about:
///
///     https://site.api.espn.com/apis/site/v2/sports/{sport}/{league}/scoreboard
///
/// Only the handful of fields we render are decoded — ESPN returns a very large
/// document and pinning ourselves to more of it than we need would make this
/// brittle every time they change something.
public struct ESPNFeed {

    public var session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetch(_ competition: Competition) async throws -> [Match] {
        let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/"
                      + "\(competition.sport)/\(competition.league)/scoreboard")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        // ESPN serves a different, thinner payload to unknown agents.
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
                         forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SportsError.badResponse(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(Scoreboard.self, from: data)
        let matches = decoded.events.compactMap { convert($0, competition: competition) }

        guard let filter = competition.team, !filter.isEmpty else { return matches }
        let needle = filter.lowercased()
        return matches.filter {
            $0.home.name.lowercased().contains(needle)
                || $0.away.name.lowercased().contains(needle)
                || $0.home.abbreviation.lowercased() == needle
                || $0.away.abbreviation.lowercased() == needle
        }
    }

    // MARK: - Conversion

    private func convert(_ event: Scoreboard.Event, competition: Competition) -> Match? {
        guard let comp = event.competitions?.first,
              let competitors = comp.competitors, competitors.count >= 2
        else { return nil }

        // ESPN lists the home side with homeAway == "home"; fall back to order.
        let home = competitors.first { $0.homeAway == "home" } ?? competitors[0]
        let away = competitors.first { $0.homeAway == "away" } ?? competitors[1]

        let status = event.status ?? comp.status
        let state = status?.type?.state ?? "pre"
        let completed = status?.type?.completed ?? false
        let clock = status?.displayClock ?? ""
        let period = status?.period ?? 0

        let matchState: Match.State
        let detail: String
        switch state {
        case "in":
            matchState = .live(clock: clock)
            detail = liveDetail(sport: competition.sport, clock: clock, period: period)
        case "post":
            matchState = .finished
            detail = completed ? "FULL TIME" : (status?.type?.shortDetail ?? "ENDED")
        default:
            let date = event.date.flatMap(ESPNFeed.parseDate)
            matchState = .scheduled(date)
            detail = date.map(ESPNFeed.formatKickoff) ?? (status?.type?.shortDetail ?? "SCHEDULED")
        }

        return Match(
            league: competition.display,
            home: side(home),
            away: side(away),
            state: matchState,
            detail: detail
        )
    }

    private func side(_ competitor: Scoreboard.Competitor) -> Side {
        let team = competitor.team
        let name = team?.shortDisplayName ?? team?.displayName ?? team?.name ?? "—"
        let abbreviation = team?.abbreviation ?? String(name.prefix(3)).uppercased()
        return Side(name: name, abbreviation: abbreviation,
                    score: competitor.score.flatMap { Int($0) })
    }

    private func liveDetail(sport: String, clock: String, period: Int) -> String {
        switch sport {
        case "soccer":
            return clock.isEmpty ? "LIVE" : clock
        case "football", "hockey", "basketball":
            let label = period > 0 ? "P\(period)" : ""
            return [label, clock].filter { !$0.isEmpty }.joined(separator: " ")
        default:
            return clock.isEmpty ? "LIVE" : clock
        }
    }

    static func parseDate(_ text: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: text)
    }

    static func formatKickoff(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
            return "TODAY " + formatter.string(from: date)
        }
        if calendar.isDateInTomorrow(date) {
            formatter.dateFormat = "HH:mm"
            return "TOMORROW " + formatter.string(from: date)
        }
        formatter.dateFormat = "EEE d MMM HH:mm"
        return formatter.string(from: date).uppercased()
    }

    // MARK: - Just enough of ESPN's shape

    struct Scoreboard: Decodable {
        let events: [Event]

        struct Event: Decodable {
            let date: String?
            let status: Status?
            let competitions: [Competition]?
        }

        struct Competition: Decodable {
            let competitors: [Competitor]?
            let status: Status?
        }

        struct Competitor: Decodable {
            let homeAway: String?
            let score: String?
            let team: Team?
        }

        struct Team: Decodable {
            let abbreviation: String?
            let displayName: String?
            let shortDisplayName: String?
            let name: String?
        }

        struct Status: Decodable {
            let displayClock: String?
            let period: Int?
            let type: StatusType?
        }

        struct StatusType: Decodable {
            let state: String?
            let completed: Bool?
            let shortDetail: String?
        }
    }
}
