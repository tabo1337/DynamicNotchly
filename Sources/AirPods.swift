import CoreAudio
import Foundation

struct AirPods: Equatable {
    var address: String
    var name: String
    var symbol: String
    /// Kulaklıkların en düşük şarjı (0–1). Henüz okunmadıysa `nil`.
    var buds: Double?
    var chargingCase: Double?

    static let sample = AirPods(address: "sample", name: "AirPods Pro", symbol: "airpods.pro", buds: 0.85, chargingCase: 0.51)
}

/// AirPods bağlandığında haber verir.
///
/// Bluetooth yerine ses sistemini dinler: AirPods bağlanınca yeni bir ses aygıtı olarak belirir.
/// Böylece Bluetooth izni gerekmez ve sürekli tarama yapılmaz.
final class AirPodsMonitor: @unchecked Sendable {
    var onConnect: (@MainActor (AirPods) -> Void)?
    var onBattery: (@MainActor (AirPods) -> Void)?

    private let queue = DispatchQueue(label: "DynamicNotchly.airpods", qos: .userInitiated)
    private var connected: Set<String> = []
    private var lastSeen: [String: Date] = [:]
    /// Arama başlarken aygıt kısa süre kaybolup geri gelir; bunu yeni bağlantı sayma.
    private let flicker: TimeInterval = 5

    func start() {
        queue.async { [self] in
            // Uygulama açılırken zaten bağlı olanlar için bildirim gösterilmez.
            connected = Set(AudioDevices.airPods().map(\.address))
            var property = AudioDevices.address(kAudioHardwarePropertyDevices)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &property, queue) { [weak self] _, _ in
                self?.devicesChanged()
            }
        }
    }

    private func devicesChanged() {
        let current = AudioDevices.airPods()
        let now = Date()
        let addresses = Set(current.map(\.address))
        for gone in connected.subtracting(addresses) { lastSeen[gone] = now }
        let new = current.first { device in
            !connected.contains(device.address)
                && now.timeIntervalSince(lastSeen[device.address] ?? .distantPast) > flicker
        }
        connected = addresses
        guard let new else { return }
        Task { @MainActor in onConnect?(new) }
        readBattery(of: new, attempts: 4)
    }

    /// Şarj bilgisi bağlantıdan biraz sonra gelir; birkaç kez denenir.
    private func readBattery(of device: AirPods, attempts: Int) {
        guard attempts > 0, connected.contains(device.address) else { return }
        if let updated = BluetoothBattery.read(into: device) {
            Task { @MainActor in onBattery?(updated) }
        } else {
            queue.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.readBattery(of: device, attempts: attempts - 1)
            }
        }
    }
}

private enum AudioDevices {
    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func airPods() -> [AirPods] {
        var found: [String: AirPods] = [:]
        for id in all() where isBluetooth(id) {
            guard let uid = string(id, kAudioDevicePropertyDeviceUID) else { continue }
            // Mikrofon ve hoparlör aynı adresle ("AA-BB-…:input" / ":output") ayrı görünür.
            let address = BluetoothBattery.normalize(uid.components(separatedBy: ":").first ?? uid)
            if let device = AirPodsModel.match(address: address, name: string(id, kAudioObjectPropertyName) ?? "",
                                               modelUID: string(id, kAudioDevicePropertyModelUID) ?? "") {
                found[address] = device
            }
        }
        return found.values.sorted { $0.address < $1.address }
    }

    private static func all() -> [AudioObjectID] {
        var property = address(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func isBluetooth(_ id: AudioObjectID) -> Bool {
        var property = address(kAudioDevicePropertyTransportType)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

enum AirPodsModel {
    private static let models: [Int: (name: String, symbol: String)] = [
        0x2002: ("AirPods", "airpods"), 0x200F: ("AirPods", "airpods"),
        0x2013: ("AirPods", "airpods.gen3"),
        0x2019: ("AirPods 4", "airpods.gen4"), 0x201B: ("AirPods 4", "airpods.gen4"),
        0x200E: ("AirPods Pro", "airpodspro"), 0x2014: ("AirPods Pro", "airpodspro"),
        0x2024: ("AirPods Pro", "airpodspro"), 0x2027: ("AirPods Pro", "airpodspro"),
        0x200A: ("AirPods Max", "airpodsmax"), 0x201F: ("AirPods Max", "airpodsmax"),
    ]

    /// Önce ürün numarasına ("2027 4c": ürün, üretici), tanınmazsa ada bakar.
    /// Böylece adı değiştirilmiş AirPods da, ileride çıkacak modeller de yakalanır.
    static func match(address: String, name: String, modelUID: String) -> AirPods? {
        let parts = modelUID.split(separator: " ").compactMap { Int($0, radix: 16) }
        if parts.count == 2, parts[1] == 0x4C, let model = models[parts[0]] {
            return AirPods(address: address, name: model.name, symbol: model.symbol)
        }
        guard name.localizedCaseInsensitiveContains("airpods") else { return nil }
        if name.localizedCaseInsensitiveContains("max") { return AirPods(address: address, name: "AirPods Max", symbol: "airpodsmax") }
        if name.localizedCaseInsensitiveContains("pro") { return AirPods(address: address, name: "AirPods Pro", symbol: "airpodspro") }
        return AirPods(address: address, name: "AirPods", symbol: "airpods")
    }
}

enum BluetoothBattery {
    static func normalize(_ address: String) -> String {
        address.uppercased().filter(\.isHexDigit)
    }

    static func read(into device: AirPods) -> AirPods? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/system_profiler")
        process.arguments = ["-json", "SPBluetoothDataType"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(data, into: device)
    }

    static func parse(_ data: Data, into device: AirPods) -> AirPods? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let section = (root["SPBluetoothDataType"] as? [[String: Any]])?.first,
              let devices = section["device_connected"] as? [[String: [String: Any]]]
        else { return nil }

        for info in devices.flatMap(\.values) {
            guard let address = info["device_address"] as? String, normalize(address) == device.address else { continue }
            // Sistem diline göre "%85" ya da "85%" gelir.
            func level(_ key: String) -> Double? {
                (info["device_batteryLevel" + key] as? String).flatMap { Double($0.filter(\.isNumber)) }.map { $0 / 100 }
            }
            var result = device
            result.buds = [level("Left"), level("Right")].compactMap { $0 }.min() ?? level("Main")
            result.chargingCase = level("Case")
            return result.buds == nil && result.chargingCase == nil ? nil : result
        }
        return nil
    }
}
