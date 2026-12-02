import AudioToolbox
import Foundation

/// Som de bateria do próprio Mac (o chime de carregar) nos avisos de bateria
/// da ilha. Ao ligar o cabo o macOS já toca esse som sozinho (PowerChime),
/// então aqui ele entra nos outros avisos: bateria fraca, carregada e
/// acessório com bateria fraca. Desliga com defaults forkBatterySound=false.
enum MochiBatterySound {
    static let defaultsKey = "forkBatterySound"
    private static let chime = URL(fileURLWithPath:
        "/System/Library/CoreServices/PowerChime.app/Contents/Resources/connect_power.aif")

    static func play(defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: defaultsKey) as? Bool ?? true,
              FileManager.default.fileExists(atPath: chime.path) else { return }
        var sound: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(chime as CFURL, &sound) == noErr else { return }
        // Toca mesmo com "efeitos sonoros da interface" desligado, como o cadeado.
        var interface: UInt32 = 0
        AudioServicesSetProperty(kAudioServicesPropertyIsUISound, UInt32(MemoryLayout<SystemSoundID>.size), &sound,
                                 UInt32(MemoryLayout<UInt32>.size), &interface)
        AudioServicesPlaySystemSoundWithCompletion(sound) { AudioServicesDisposeSystemSoundID(sound) }
    }
}
