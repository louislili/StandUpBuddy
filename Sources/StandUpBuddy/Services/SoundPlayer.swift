import Foundation
import AVFoundation

final class SoundPlayer {
    private var activePlayers: [AVAudioPlayer] = []
    var enabled: Bool = true

    func play(_ name: String, volume: Float = 0.8, rate: Float = 1.0) {
        guard enabled else { return }
        let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: name, withExtension: "wav")
        guard let url, let p = try? AVAudioPlayer(contentsOf: url) else { return }
        // 清理已播完的旧播放器，允许不同音效/多波礼花自然叠音
        activePlayers.removeAll { !$0.isPlaying }
        p.volume = volume
        p.enableRate = true
        p.rate = rate
        p.prepareToPlay()
        p.play()
        activePlayers.append(p)
    }

    func prewarm() {
        for name in ["fanfare", "chime", "pop", "warning", "thud_grade", "thud_score", "bang1", "bang2", "bang3", "crowd_cheer", "applause", "crowd_whoop", "crowd_big", "sweep_rise", "level_up"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds")
                    ?? Bundle.main.url(forResource: name, withExtension: "wav"),
                  let p = try? AVAudioPlayer(contentsOf: url) else { continue }
            p.prepareToPlay()
        }
    }
}
