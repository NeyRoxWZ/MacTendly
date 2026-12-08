import Darwin
import Foundation
import IOKit

/// État d'une permission, constaté et jamais supposé.
public enum PermissionState: Sendable, Equatable {
    case granted
    case denied
    /// Impossible à déterminer de façon fiable sur ce Mac.
    case unknown
}

public enum PermissionProbe {
    /// Accès complet au disque : on tente d'ouvrir en lecture un fichier protégé par TCC.
    /// Aucune donnée n'est lue.
    public static func fullDiskAccess() -> PermissionState {
        let home = NSHomeDirectory()
        // Plusieurs témoins : macOS 27 refuse certains fichiers même avec l'accès complet.
        let probes = [home + "/Library/Safari/Bookmarks.plist", home + "/Library/Safari/History.db",
                      home + "/Library/Application Support/com.apple.TCC/TCC.db",
                      home + "/Library/Containers/com.apple.stocks", "/Library/Application Support/com.apple.TCC/TCC.db"]
        var denied = false
        for path in probes {
            let fd = open(path, O_RDONLY | O_CLOEXEC)
            if fd >= 0 { close(fd); return .granted }
            if errno == EPERM || errno == EACCES { denied = true }
        }
        return denied ? .denied : .unknown
    }
}

/// Informations sur ce Mac, pour l'écran Réglages et l'assistant.
public enum SystemInfo {
    public static var osVersion: String { ProcessInfo.processInfo.operatingSystemVersionString }

    /// « 27.2.1 »
    public static var osNumber: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }

    /// « MacBook Air » sur Apple Silicon ; l'identifiant technique sur les Mac Intel, qui ne publient pas ce nom.
    public static var modelName: String? {
        let product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        if product != 0 {
            defer { IOObjectRelease(product) }
            if let data = IORegistryEntryCreateCFProperty(product, "product-name" as CFString, nil, 0)?.takeRetainedValue() as? Data,
               let name = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self).components(separatedBy: " (").first, !name.isEmpty {
                return name
            }
        }
        var buffer = [CChar](repeating: 0, count: 128), size = 128
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// « Apple M5 »
    public static var chip: String {
        var buffer = [CChar](repeating: 0, count: 128), size = 128
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return architecture }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public static var architecture: String {
        #if arch(arm64)
        "Apple Silicon (arm64)"
        #elseif arch(x86_64)
        isTranslated ? "Intel (x86_64) sous Rosetta" : "Intel (x86_64)"
        #else
        "inconnue"
        #endif
    }

    /// Vrai si le binaire Intel tourne sous Rosetta sur un Mac Apple Silicon.
    public static var isTranslated: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &value, &size, nil, 0) == 0 && value == 1
    }
}
