import AVFoundation
import SwiftUI
import UIKit

/// UIKit container backed directly by `AVSampleBufferDisplayLayer` with zero-crop `.resizeAspect` scaling.
final class SampleBufferContainerView: UIView {
    override static var layerClass: AnyClass {
        AVSampleBufferDisplayLayer.self
    }

    var displayLayer: AVSampleBufferDisplayLayer? {
        layer as? AVSampleBufferDisplayLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayer()
    }

    private func configureLayer() {
        backgroundColor = .black
        displayLayer?.videoGravity = .resizeAspect
    }
}

/// SwiftUI bridge hosting `AVSampleBufferDisplayLayer` for low-latency H.264 RTSP-over-TCP playback.
struct RTSPVideoPlayerView: UIViewRepresentable {
    let player: RTSPStreamPlayer

    func makeUIView(context: Context) -> SampleBufferContainerView {
        let view = SampleBufferContainerView()
        if let layer = view.displayLayer {
            player.attachDisplayLayer(layer)
        }
        return view
    }

    func updateUIView(_ uiView: SampleBufferContainerView, context: Context) {
        if let layer = uiView.displayLayer {
            layer.videoGravity = .resizeAspect
            player.attachDisplayLayer(layer)
        }
    }
}
