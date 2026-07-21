import AppKit

protocol TypingSoundPlaying: AnyObject {
    func playStart()
    func playStop()
    func playComplete()
}

final class TypingSoundPlayer: TypingSoundPlaying {
    private let sound = NSSound(named: NSSound.Name("Tink"))

    func playStart() {
        play()
    }

    func playStop() {
        play()
    }

    func playComplete() {
        play()
    }

    private func play() {
        if let sound {
            sound.stop()
            if sound.play() {
                return
            }
        }

        NSSound.beep()
    }
}
