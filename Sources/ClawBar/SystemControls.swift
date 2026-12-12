import CoreAudio
import CoreGraphics
import Darwin

/// Local Mac controls used by the optional Touch Bar steppers and mute button.
/// Brightness uses Apple's private DisplayServices API because macOS has no
/// public API for changing the built-in display's brightness.
enum SystemControls {
    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32

    private static let displayServices = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
        RTLD_LAZY
    )

    private static let getBrightness: GetBrightness? = {
        guard let displayServices,
              let symbol = dlsym(displayServices, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }()

    private static let setBrightness: SetBrightness? = {
        guard let displayServices,
              let symbol = dlsym(displayServices, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: SetBrightness.self)
    }()

    static func displayBrightness() -> Float? {
        guard let getBrightness else { return nil }
        var value: Float = 0
        guard getBrightness(CGMainDisplayID(), &value) == 0, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    @discardableResult
    static func setDisplayBrightness(_ value: Float) -> Bool {
        guard let setBrightness, value.isFinite else { return false }
        return setBrightness(CGMainDisplayID(), min(1, max(0, value))) == 0
    }

    static func outputVolume() -> Float? {
        guard let device = defaultOutputDevice() else { return nil }
        for selector in volumeSelectors {
            guard let value = readScalar(device: device, selector: selector) else { continue }
            return min(1, max(0, value))
        }
        return nil
    }

    @discardableResult
    static func setOutputVolume(_ value: Float) -> Bool {
        guard let device = defaultOutputDevice(), value.isFinite else { return false }
        let clamped = min(1, max(0, value))
        for selector in volumeSelectors where setScalar(clamped, device: device, selector: selector) {
            return true
        }
        return false
    }

    static func outputMuted() -> Bool? {
        guard let device = defaultOutputDevice() else { return nil }
        for selector in muteSelectors {
            guard let value = readUInt32(device: device, selector: selector) else { continue }
            return value != 0
        }
        return nil
    }

    @discardableResult
    static func setOutputMuted(_ muted: Bool) -> Bool {
        guard let device = defaultOutputDevice() else { return false }
        let value: UInt32 = muted ? 1 : 0
        for selector in muteSelectors where setUInt32(value, device: device, selector: selector) {
            return true
        }
        return false
    }

    private static var volumeSelectors: [AudioObjectPropertySelector] {
        // AudioHardwareService.h defines this selector as 'vmvc', but the
        // constant is not imported by every CoreAudio Swift SDK overlay.
        [AudioObjectPropertySelector(0x766D_7663), kAudioDevicePropertyVolumeScalar]
    }

    private static var muteSelectors: [AudioObjectPropertySelector] {
        [kAudioDevicePropertyMute]
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        )
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func propertyAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func readScalar(device: AudioDeviceID, selector: AudioObjectPropertySelector) -> Float? {
        var address = propertyAddress(selector)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr,
              value.isFinite else { return nil }
        return value
    }

    private static func setScalar(_ value: Float, device: AudioDeviceID, selector: AudioObjectPropertySelector) -> Bool {
        var address = propertyAddress(selector)
        guard AudioObjectHasProperty(device, &address) else { return false }
        var mutableValue = Float32(value)
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &mutableValue) == noErr
    }

    private static func readUInt32(device: AudioDeviceID, selector: AudioObjectPropertySelector) -> UInt32? {
        var address = propertyAddress(selector)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func setUInt32(_ value: UInt32, device: AudioDeviceID, selector: AudioObjectPropertySelector) -> Bool {
        var address = propertyAddress(selector)
        guard AudioObjectHasProperty(device, &address) else { return false }
        var mutableValue = value
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &mutableValue) == noErr
    }
}
