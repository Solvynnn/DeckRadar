import SwiftUI
import UIKit

/// Главная логика: кадр -> ник и клан -> колода -> окошко.
@MainActor
final class Radar: ObservableObject {
    @Published var status = "Включи запись экрана и зайди в катку"
    @Published var seen = "Пока ничего"
    @Published var gotFrames = false
    @Published var key: String = UserDefaults.standard.string(forKey: "key") ?? "" {
        didSet { UserDefaults.standard.set(key.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "key") }
    }

    let pip = Pip()
    private let server = FrameServer()
    private let reading = DispatchQueue(label: "deckradar.ocr", qos: .userInitiated)
    private var busy = false
    private var previous: Opponent?
    private var current: Opponent?
    private var attempts = 0
    private var done = false
    private var networkFailed = false
    private var lastBattle = Date.distantPast
    private var found: Found?
    private var index = 0
    private var icons: [Int: UIImage] = [:]
    private var search: Task<Void, Never>?

    func start() {
        pip.onSkip = { [weak self] step in Task { @MainActor in self?.turn(step) } }
        pip.onError = { [weak self] text in Task { @MainActor in self?.status = text } }
        pip.setUp()
        pip.show(Picture.message("Deck Radar", "Жду катку"))
        server.onFrame = { [weak self] data in Task { @MainActor in self?.take(data) } }
        server.start()
    }

    func testKey() {
        status = "Проверяю ключ..."
        let api = ClashApi(key: savedKey)
        Task {
            do {
                try await api.checkKey()
                status = "Ключ работает"
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private var savedKey: String { UserDefaults.standard.string(forKey: "key") ?? "" }

    private func take(_ data: Data) {
        gotFrames = true
        guard !busy else { return }
        busy = true
        reading.async { [weak self] in
            let foe = BattleReader.read(jpeg: data)
            Task { @MainActor in
                self?.busy = false
                self?.handle(foe)
            }
        }
    }

    private func handle(_ foe: Opponent?) {
        guard let foe else {
            previous = nil
            if current != nil, Date().timeIntervalSince(lastBattle) > 8 { reset() }
            return
        }
        lastBattle = Date()
        seen = foe.name + " / " + (foe.clan ?? "клан не прочитан")
        // Одному кадру не верим: ник должен совпасть два раза подряд.
        let steady = previous.map { BattleReader.similarity($0.name, foe.name) >= 0.8 } ?? false
        previous = foe
        guard steady else { return }
        if let known = current, BattleReader.similarity(known.name, foe.name) < 0.5 { reset() }
        guard !done, search == nil, attempts < 4 else { return }
        // Повторяем поиск, только если текст прочитался по-другому.
        if attempts > 0, foe == current, !networkFailed { return }
        current = foe
        attempts += 1
        lookUp(foe)
    }

    private func reset() {
        search?.cancel()
        search = nil
        current = nil
        found = nil
        done = false
        attempts = 0
        networkFailed = false
        status = "Жду катку"
        pip.show(Picture.message("Deck Radar", "Жду катку"))
    }

    private func lookUp(_ foe: Opponent) {
        guard !savedKey.isEmpty else {
            status = "Сначала вставь ключ игры"
            pip.show(Picture.message("Нет ключа", "Вставь его в Deck Radar"))
            return
        }
        networkFailed = false
        status = "Ищу: " + foe.name
        pip.show(Picture.message(foe.name, "Ищу колоду..."))
        let api = ClashApi(key: savedKey)
        search = Task {
            do {
                let result = try await api.find(foe)
                guard !Task.isCancelled else { return }
                found = result
                index = 0
                done = true
                status = "Нашёл: " + result.name + ", клан " + result.clan
                redraw()
                await loadIcons(result)
                guard !Task.isCancelled else { return }
                redraw()
            } catch {
                guard !Task.isCancelled else { return }
                networkFailed = error is URLError
                let text = networkFailed ? "Нет ответа от сервера, пробую ещё" : error.localizedDescription
                status = text
                pip.show(Picture.message("Не нашёл", text))
            }
            search = nil
        }
    }

    private func loadIcons(_ result: Found) async {
        let cards = result.decks.flatMap { $0.cards }.filter { icons[$0.id] == nil }
        await withTaskGroup(of: (Int, UIImage?).self) { group in
            for card in cards {
                guard let text = card.icon, let url = URL(string: text) else { continue }
                let id = card.id
                group.addTask {
                    let data = try? await URLSession.shared.data(from: url).0
                    return (id, data.flatMap { UIImage(data: $0) })
                }
            }
            for await (id, icon) in group { icons[id] = icon }
        }
    }

    private func turn(_ step: Int) {
        guard let found else { return }
        index = (index + step + found.decks.count) % found.decks.count
        redraw()
    }

    private func redraw() {
        guard let found else { return }
        pip.show(Picture.deck(found, index, icons))
    }
}
