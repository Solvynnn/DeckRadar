import Foundation

struct Card: Codable {
    struct Icons: Codable {
        let medium: String?
        let evolutionMedium: String?
    }
    let id: Int
    let name: String
    let elixirCost: Int?
    let evolutionLevel: Int?
    let iconUrls: Icons?

    var icon: String? {
        if (evolutionLevel ?? 0) > 0, let evo = iconUrls?.evolutionMedium { return evo }
        return iconUrls?.medium
    }
}

struct Deck {
    var cards: [Card]
    var percent: Int?
    var games: Int
    var score: Double

    var elixir: Double {
        let costs = cards.compactMap { $0.elixirCost }.filter { $0 > 0 }
        return costs.isEmpty ? 0 : Double(costs.reduce(0, +)) / Double(costs.count)
    }
}

struct Found {
    let name: String
    let clan: String
    let decks: [Deck]
}

struct Problem: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

struct ClashApi {
    let key: String

    private struct Page<Item: Codable>: Codable {
        struct Paging: Codable {
            struct Cursors: Codable { let after: String? }
            let cursors: Cursors?
        }
        let items: [Item]
        let paging: Paging?
    }
    private struct Clan: Codable { let tag: String; let name: String }
    private struct Member: Codable { let tag: String; let name: String }
    private struct Player: Codable { let currentDeck: [Card]? }
    private struct Side: Codable { let tag: String?; let cards: [Card]? }
    private struct Battle: Codable {
        let battleTime: String
        let deckSelection: String?
        let team: [Side]
        let opponent: [Side]
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let pairs = query.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
        let tail = pairs.isEmpty ? "" : "?" + pairs.joined(separator: "&")
        let address = "https://proxy.royaleapi.dev/v1" + path.replacingOccurrences(of: "#", with: "%23") + tail
        guard let url = URL(string: address) else { throw Problem(text: "Плохой запрос") }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 403: throw Problem(text: "Ключ не подошёл. IP у ключа: 45.79.218.79")
        case 404: throw Problem(text: "Не найдено")
        case 429: throw Problem(text: "Слишком много запросов, подожди")
        case 503: throw Problem(text: "В игре техработы")
        default: throw Problem(text: "Ошибка API \(status)")
        }
    }

    func checkKey() async throws {
        let _: Page<Card> = try await get("/cards")
    }

    func find(_ foe: Opponent) async throws -> Found {
        guard let clanName = foe.clan, clanName.count >= 3 else {
            throw Problem(text: "\(foe.name): без клана не найти")
        }
        let clans = try await findClans(clanName)
        guard !clans.isEmpty else { throw Problem(text: "\(foe.name): клан не найден") }
        let people = await members(of: clans)
        let scored = people.map { ($0, BattleReader.similarity($0.0.name, foe.name)) }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= 0.7 else {
            throw Problem(text: "\(foe.name): нет в клане \(clanName)")
        }
        let (member, clan) = best.0
        let decks = try await decks(of: member.tag)
        guard !decks.isEmpty else { throw Problem(text: "\(member.name): колод не видно") }
        return Found(name: member.name, clan: clan, decks: decks)
    }

    private func findClans(_ name: String) async throws -> [Clan] {
        var exact: [Clan] = [], close: [(Clan, Double)] = []
        var after: String?
        for _ in 0..<4 {
            var query = ["name": name, "limit": "100"]
            if let after { query["after"] = after }
            let page: Page<Clan> = try await get("/clans", query)
            for clan in page.items {
                let score = BattleReader.similarity(clan.name, name)
                if score == 1 { exact.append(clan) } else if score >= 0.75 { close.append((clan, score)) }
            }
            after = page.paging?.cursors?.after
            if after == nil || exact.count >= 40 { break }
        }
        if !exact.isEmpty { return Array(exact.prefix(40)) }
        return close.sorted { $0.1 > $1.1 }.prefix(10).map { $0.0 }
    }

    private func members(of clans: [Clan]) async -> [(Member, String)] {
        await withTaskGroup(of: [(Member, String)].self) { group in
            for clan in clans {
                group.addTask {
                    let page: Page<Member>? = try? await self.get("/clans/\(clan.tag)/members")
                    return (page?.items ?? []).map { ($0, clan.name) }
                }
            }
            var all: [(Member, String)] = []
            for await part in group { all += part }
            return all
        }
    }

    private func decks(of tag: String) async throws -> [Deck] {
        let battles: [Battle] = try await get("/players/\(tag)/battlelog")
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyyMMdd'T'HHmmss.SSS'Z'"
        var decks: [Set<Int>: Deck] = [:]
        for battle in battles where battle.team.count == 1 && battle.opponent.count == 1 {
            // Драфт, 2 на 2 и дуэли не показывают обычную колоду.
            guard (battle.deckSelection ?? "collection") == "collection",
                  let cards = battle.team[0].cards, cards.count == 8 else { continue }
            let date = format.date(from: battle.battleTime) ?? Date()
            let hours = max(0, Date().timeIntervalSince(date) / 3600)
            let id = Set(cards.map { $0.id })
            var deck = decks[id] ?? Deck(cards: cards, percent: nil, games: 0, score: 0)
            deck.games += 1
            deck.score += pow(0.5, hours / 24)
            decks[id] = deck
        }
        let total = decks.values.reduce(0) { $0 + $1.score }
        if total > 0 {
            return decks.values.sorted { $0.score > $1.score }.prefix(3).map { deck in
                var copy = deck
                copy.percent = Int((100 * deck.score / total).rounded())
                return copy
            }
        }
        let player: Player = try await get("/players/\(tag)")
        guard let cards = player.currentDeck, !cards.isEmpty else { return [] }
        return [Deck(cards: cards, percent: nil, games: 0, score: 0)]
    }
}
