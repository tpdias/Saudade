import Foundation
#if os(macOS)
import AppKit
import CoreAudio
#else
import UIKit
#endif

/// How the app's sound comes out, as far as the tutorial has to know.
enum SoundOutput {
    /// The Mac's volume is at zero or muted, so nothing can be heard. False where that can't be told
    /// (many displays and HDMI outputs have no volume of their own), and on iPhone and iPad.
    static var isSilent: Bool {
        #if os(macOS)
        guard let device: AudioDeviceID = value(of: AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, or: 0),
              device != 0 else { return false }
        if let muted: UInt32 = value(of: device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, or: 0), muted != 0 { return true }
        if let volume: Float32 = value(of: device, kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, or: 1) { return volume <= 0.001 }
        // No main volume, only one for each side.
        let sides = [UInt32(1), 2].compactMap { value(of: device, kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, $0, or: Float32(1)) }
        return !sides.isEmpty && sides.allSatisfy { $0 <= 0.001 }
        #else
        return false
        #endif
    }

    /// Lower while VoiceOver is on, so that it is heard over the music.
    @MainActor static var tutorialLevel: Double {
        #if os(macOS)
        NSWorkspace.shared.isVoiceOverEnabled ? 0.5 : 1
        #else
        UIAccessibility.isVoiceOverRunning ? 0.5 : 1
        #endif
    }

    #if os(macOS)
    private static func value<T>(of object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope,
                                 _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, or start: T) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var value = start, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) } == noErr ? value : nil
    }
    #endif
}
