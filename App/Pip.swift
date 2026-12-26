import AVKit
import UIKit

/// Окошко поверх игры: система показывает его как видео «картинка в картинке».
final class Pip: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    let layer = AVSampleBufferDisplayLayer()
    var onSkip: ((Int) -> Void)?
    var onError: ((String) -> Void)?
    private var controller: AVPictureInPictureController?
    private var image: UIImage?
    private var timer: Timer?

    func setUp() {
        guard controller == nil else { return }
        layer.videoGravity = .resizeAspect
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? audio.setActive(true)
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            onError?("Айфон не поддерживает картинку в картинке")
            return
        }
        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let made = AVPictureInPictureController(contentSource: source)
        made.delegate = self
        made.canStartPictureInPictureAutomaticallyFromInline = true
        controller = made
        // Кадр обновляем постоянно, чтобы окно не погасло.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.push() }
    }

    func show(_ picture: UIImage) {
        image = picture
        push()
    }

    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            controller.startPictureInPicture()
        }
    }

    private func push() {
        guard let image, let sample = Pip.sample(image) else { return }
        if layer.status == .failed { layer.flush() }
        layer.enqueue(sample)
    }

    private static func sample(_ image: UIImage) -> CMSampleBuffer? {
        guard let picture = image.cgImage else { return nil }
        let options: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()]
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, picture.width, picture.height, kCVPixelFormatType_32BGRA,
                            options as CFDictionary, &made)
        guard let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: picture.width,
                                height: picture.height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)
        context?.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        CVPixelBufferUnlockBaseAddress(buffer, [])

        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var result: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &result)
        if let result,
           let list = CMSampleBufferGetSampleAttachmentsArray(result, createIfNecessary: true) as? [NSMutableDictionary],
           let first = list.first {
            first[kCMSampleAttachmentKey_DisplayImmediately as String] = true
        }
        return result
    }

    // MARK: система спрашивает про «видео»

    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}

    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        let half = CMTime(seconds: 43_200, preferredTimescale: 600)
        return CMTimeRange(start: now - half, end: now + half)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        onSkip?(skipInterval.seconds < 0 ? -1 : 1)
        completionHandler()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        onError?("Окошко не открылось: " + error.localizedDescription)
    }
}
