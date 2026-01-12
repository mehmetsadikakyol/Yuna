import UIKit
import AVFoundation

final class PlayerUIView: UIView {

    private let player = AVQueuePlayer()
    private var playerLooper: AVPlayerLooper?

    init(videoName: String) {
        super.init(frame: .zero)

        guard let url = Bundle.main.url(forResource: videoName, withExtension: "mp4") else {
            fatalError("Video not found: \(videoName).mp4")
        }

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)

        playerLooper = AVPlayerLooper(player: player, templateItem: item)

        let playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(playerLayer)

        player.isMuted = true
     
        
        NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(appDidBecomeActive),
                    name: UIApplication.didBecomeActiveNotification,
                    object: nil
                )
        
        player.play()
        player.isMuted = true
    }

    @objc func appDidBecomeActive() {
        if (player != nil)
        {
            //player.seek(to: .zero)
            if player.timeControlStatus != .playing {
                player.play()
            }
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.sublayers?.first?.frame = bounds
    }
}
