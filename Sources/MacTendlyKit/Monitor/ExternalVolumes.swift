import DiskArbitration
import Foundation

public struct ExternalVolume: Sendable {
    public let url: URL
    public let name: String
    public let identifier: String

    public static func connected(at url: URL) -> Self? {
        let keys: Set<URLResourceKey> = [.volumeURLKey, .volumeNameKey, .volumeUUIDStringKey,
                                        .volumeIsInternalKey, .volumeIsLocalKey, .volumeIsBrowsableKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              (values.allValues[.volumeURLKey] as? URL)?.path == url.path,
              FileInspector.realPath(url.path) == url.path,
              let session = DASessionCreate(nil), let disk = DADiskCreateFromVolumePath(nil, session, url as CFURL),
              let description = DADiskCopyDescription(disk) as? [String: Any],
              Self.eligible(local: values.volumeIsLocal, internalDrive: values.volumeIsInternal,
                            browsable: values.volumeIsBrowsable,
                            deviceProtocol: description[kDADiskDescriptionDeviceProtocolKey as String] as? String)
        else { return nil }
        guard let identity = try? FileInspector.identity(atPath: url.path) else { return nil }
        let bsd = description[kDADiskDescriptionMediaBSDNameKey as String] as? String ?? ""
        let identifier = values.volumeUUIDString ?? "\(bsd):\(identity.device):\(identity.inode):\(url.lastPathComponent)"
        return Self(url: url, name: values.volumeName ?? url.lastPathComponent, identifier: identifier)
    }

    static func eligible(local: Bool?, internalDrive: Bool?, browsable: Bool?, deviceProtocol: String?) -> Bool {
        local == true && internalDrive == false && browsable == true
            && deviceProtocol?.lowercased().contains("disk image") == false
    }
}
