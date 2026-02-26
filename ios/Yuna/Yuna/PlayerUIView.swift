import UIKit
import AVFoundation

final class PlayerUIView: UIView {

    private let player = AVQueuePlayer()
    private var playerLooper: AVPlayerLooper?

    private let playerLayer = AVPlayerLayer()
    /// height / width — portrait video için > 1
    private var videoAspectRatio: CGFloat = 4.0 / 3.0

    init(videoName: String) {
        super.init(frame: .zero)

        guard let url = Bundle.main.url(forResource: videoName, withExtension: "mp4") else {
            fatalError("Video not found: \(videoName).mp4")
        }

        let asset = AVURLAsset(url: url)

        // Video doğal boyutunu oku (yerel dosya, senkron çalışır)
        if let track = asset.tracks(withMediaType: .video).first {
            let size = track.naturalSize.applying(track.preferredTransform)
            let w = abs(size.width), h = abs(size.height)
            if w > 0 { videoAspectRatio = h / w }
        }

        let item = AVPlayerItem(asset: asset)

        playerLooper = AVPlayerLooper(player: player, templateItem: item)

        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(playerLayer)

        // ✅ taşmayı kes
        clipsToBounds = true
        layer.masksToBounds = true

        player.isMuted = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )

        player.play()
    }

    @objc func appDidBecomeActive() {
        if player.timeControlStatus != .playing {
            player.play()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let scaledH = w * videoAspectRatio
        if scaledH > bounds.height {
            // Video yüksekliği fazla → y=0’dan başlat, alttan kırp (baş hep görünür)
            playerLayer.frame = CGRect(x: 0, y: 0, width: w, height: scaledH)
        } else {
            playerLayer.frame = bounds
        }
    }
}
