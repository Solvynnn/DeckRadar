import CoreImage
import CoreMedia
import ImageIO
import Network
import QuartzCore
import ReplayKit

final class SampleHandler: RPBroadcastSampleHandler {
    private let queue = DispatchQueue(label: "deckradar.link")
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var connection: NWConnection?
    private var ready = false
    private var sending = false
    private var lastFrame: Double = 0
    private var stopped = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        queue.async { self.connect() }
    }

    override func broadcastFinished() {
        queue.sync {
            stopped = true
            connection?.cancel()
        }
    }

    private func connect() {
        guard !stopped else { return }
        let port = NWEndpoint.Port(rawValue: Link.port)!
        let link = NWConnection(host: "127.0.0.1", port: port, using: .tcp)
        connection = link
        link.stateUpdateHandler = { [weak self, weak link] state in
            guard let self, let link, link === self.connection else { return }
            switch state {
            case .ready:
                self.ready = true
            case .failed, .waiting, .cancelled:
                self.drop()
            default:
                break
            }
        }
        link.start(queue: queue)
    }

    /// Приложение закрыто или ещё не слушает: пробуем снова через секунду.
    private func drop() {
        guard let old = connection else { return }
        connection = nil
        ready = false
        sending = false
        old.cancel()
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.connect() }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .video else { return }
        let now = CACurrentMediaTime()
        guard now - lastFrame >= 0.7 else { return }
        let free: Bool = queue.sync { ready && !sending }
        guard free, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = now
        autoreleasepool {
            guard let jpeg = strip(pixels, sampleBuffer) else { return }
            var size = UInt32(jpeg.count).bigEndian
            var packet = Data(bytes: &size, count: 4)
            packet.append(jpeg)
            queue.async { self.send(packet) }
        }
    }

    private func send(_ packet: Data) {
        guard ready, !sending, let link = connection else { return }
        sending = true
        link.send(content: packet, completion: .contentProcessed { [weak self] error in
            guard let self, link === self.connection else { return }
            self.sending = false
            if error != nil { self.drop() }
        })
    }

    private func strip(_ pixels: CVPixelBuffer, _ sample: CMSampleBuffer) -> Data? {
        var orientation = CGImagePropertyOrientation.up
        if let raw = CMGetAttachment(sample, key: RPVideoSampleOrientationKey as CFString,
                                     attachmentModeOut: nil) as? NSNumber,
           let value = CGImagePropertyOrientation(rawValue: raw.uint32Value) {
            orientation = value
        }
        let image = CIImage(cvPixelBuffer: pixels).oriented(orientation)
        let full = image.extent
        guard full.height > full.width else { return nil }
        let height = full.width * CGFloat(Link.stripRatio)
        let top = CGRect(x: full.minX, y: full.maxY - height, width: full.width, height: height)
        let cropped = image.cropped(to: top)
            .transformed(by: CGAffineTransform(translationX: -top.minX, y: -top.minY))
        let key = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        return context.jpegRepresentation(of: cropped, colorSpace: CGColorSpaceCreateDeviceRGB(),
                                          options: [key: 0.9])
    }
}
