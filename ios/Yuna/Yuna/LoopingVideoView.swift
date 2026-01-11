import SwiftUI
import AVFoundation

struct LoopingVideoView: UIViewRepresentable {

    let videoName: String

    func makeUIView(context: Context) -> UIView {
        return PlayerUIView(videoName: videoName)
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
