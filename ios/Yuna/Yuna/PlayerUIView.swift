import UIKit
import AVFoundation

final class PlayerUIView: UIView {

    private let player = AVQueuePlayer()
    private var playerLooper: AVPlayerLooper?

    private let playerLayer = AVPlayerLayer()   // ✅ property

    init(videoName: String) {
        super.init(frame: .zero)

        guard let url = Bundle.main.url(forResource: videoName, withExtension: "mp4") else {
            fatalError("Video not found: \(videoName).mp4")
        }

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)

        playerLooper = AVPlayerLooper(player: player, templateItem: item)

        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill // fill istiyorsan kalsın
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
        playerLayer.frame = bounds   // ✅ doğru layer’a kesin frame
    }
}
