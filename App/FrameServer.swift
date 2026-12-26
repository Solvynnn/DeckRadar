import Foundation
import Network

/// Принимает кадры от записи экрана. Слушает только сам телефон, из сети недоступен.
final class FrameServer {
    var onFrame: ((Data) -> Void)?
    private let queue = DispatchQueue(label: "deckradar.server")
    private var listener: NWListener?

    func start() {
        queue.async { self.listen() }
    }

    private func listen() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Link.port)!)
        guard let server = try? NWListener(using: params) else { return retry() }
        listener = server
        server.newConnectionHandler = { [weak self] link in
            guard let self else { return }
            link.start(queue: self.queue)
            self.readSize(link)
        }
        server.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.listener?.cancel()
                self?.listener = nil
                self?.retry()
            }
        }
        server.start(queue: queue)
    }

    private func retry() {
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.listen() }
    }

    private func readSize(_ link: NWConnection) {
        link.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, _, error in
            guard let self, error == nil, let data, data.count == 4 else { return link.cancel() }
            let size = data.reduce(0) { $0 << 8 | Int($1) }
            guard size > 0, size <= Link.maxFrame else { return link.cancel() }
            self.readFrame(link, size)
        }
    }

    private func readFrame(_ link: NWConnection, _ size: Int) {
        link.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self] data, _, _, error in
            guard let self, error == nil, let data, data.count == size else { return link.cancel() }
            self.onFrame?(data)
            self.readSize(link)
        }
    }
}
