import DiskArbitration
import Foundation

struct Drive: Codable {
    let name: String
    let path: String
    let fileSystem: String
    let connection: String
    let model: String
    let isExternal: Bool
    let isWritable: Bool
    let freeBytes: Int64
    let totalBytes: Int64
}

/// Describes the volume that holds `url`.
func drive(at url: URL) -> Drive? {
    let keys: Set<URLResourceKey> = [
        .volumeURLKey, .volumeNameKey, .volumeIsInternalKey, .volumeIsRemovableKey,
        .volumeIsReadOnlyKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey,
    ]
    guard let values = try? url.resourceValues(forKeys: keys), let volume = values.volume else {
        return nil
    }

    var fs = statfs()
    guard statfs(url.path, &fs) == 0 else { return nil }
    let fileSystem = withUnsafeBytes(of: fs.f_fstypename) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }

    var connection = "unknown"
    var model = "unknown"
    var external = !(values.volumeIsInternal ?? false) || (values.volumeIsRemovable ?? false)
    if let session = DASessionCreate(kCFAllocatorDefault),
       let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, volume as CFURL),
       let info = DADiskCopyDescription(disk) as? [String: Any] {
        func text(_ key: CFString) -> String? {
            (info[key as String] as? String)?.trimmingCharacters(in: .whitespaces)
        }
        connection = text(kDADiskDescriptionDeviceProtocolKey) ?? connection
        model = text(kDADiskDescriptionDeviceModelKey) ?? model
        // The built-in SD slot reports "internal", but the card is removable media.
        if connection == "Secure Digital" { external = true }
    }

    // The startup volume "/" is sealed read-only; user data lives on its sibling volume,
    // so "/" itself is benchmarked in the home folder.
    let isStartup = volume.path == "/"
    return Drive(
        name: values.volumeName ?? volume.lastPathComponent,
        path: url.path == "/" ? NSHomeDirectory() : url.path,
        fileSystem: fileSystem,
        connection: connection,
        model: model,
        isExternal: external,
        isWritable: isStartup || !(values.volumeIsReadOnly ?? true),
        freeBytes: Int64(values.volumeAvailableCapacity ?? 0),
        totalBytes: Int64(values.volumeTotalCapacity ?? 0)
    )
}

func mountedDrives() -> [Drive] {
    let volumes = FileManager.default.mountedVolumeURLs(
        includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
    return volumes.compactMap { drive(at: $0) }
}
