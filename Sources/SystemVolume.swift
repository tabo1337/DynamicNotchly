import AudioToolbox
import CoreAudio
import Foundation

/// Mac'in ses düzeyi. Klavyeden ya da başka bir yerden değişince de güncellenir.
@MainActor
final class SystemVolume: ObservableObject {
    static let shared = SystemVolume()

    /// 0...1; çıkış aygıtı ses ayarını desteklemiyorsa (ör. bazı HDMI ekranlar) `nil`.
    @Published private(set) var level: Double?
    @Published private(set) var isMuted = false

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var listener: AudioObjectPropertyListenerBlock?

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
    private static let mute = address(kAudioDevicePropertyMute)

    private init() {
        var output = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &output, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attach() }
        }
        attach()
    }

    func set(_ value: Double) {
        guard level != nil else { return }
        let value = min(max(value, 0), 1)
        write(Self.volume, Float32(value))
        if isMuted, value > 0 { write(Self.mute, UInt32(0)) }
        level = value
    }

    func toggleMute() {
        write(Self.mute, UInt32(isMuted ? 0 : 1))
        refresh()
    }

    /// Kulaklık takılınca ya da çıkış değişince yeni aygıtı izlemeye başlar.
    private func attach() {
        if let listener {
            for var address in [Self.volume, Self.mute] {
                AudioObjectRemovePropertyListenerBlock(device, &address, .main, listener)
            }
        }
        device = read(Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal),
                      from: AudioObjectID(kAudioObjectSystemObject), AudioObjectID(kAudioObjectUnknown)) ?? AudioObjectID(kAudioObjectUnknown)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        listener = block
        for var address in [Self.volume, Self.mute] {
            AudioObjectAddPropertyListenerBlock(device, &address, .main, block)
        }
        refresh()
    }

    private func refresh() {
        let new = isSettable(Self.volume) ? read(Self.volume, from: device, Float32(0)).map(Double.init) : nil
        let muted = read(Self.mute, from: device, UInt32(0)) == 1
        if level != new { level = new }
        if isMuted != muted { isMuted = muted }
    }

    private func isSettable(_ address: AudioObjectPropertyAddress) -> Bool {
        var address = address, result = DarwinBoolean(false)
        guard AudioObjectHasProperty(device, &address) else { return false }
        return AudioObjectIsPropertySettable(device, &address, &result) == noErr && result.boolValue
    }

    private func read<T: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, from object: AudioObjectID, _ initial: T) -> T? {
        var address = address, value = initial, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func write<T: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, _ value: T) {
        guard isSettable(address) else { return }
        var address = address, value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }
}
