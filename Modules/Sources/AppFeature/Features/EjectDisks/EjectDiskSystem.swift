import Darwin
import Foundation

struct EjectDiskSystemError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum EjectDiskSystem {
    private static func run(_ executable: String, _ arguments: [String]) throws -> Data {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardInput = FileHandle.nullDevice
        // On macOS 27 hdiutil sends a deprecation notice to stderr even on success.
        process.standardError = arguments.contains("-plist") ? FileHandle.nullDevice : pipe
        process.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        try process.run()
        try pipe.fileHandleForWriting.close()
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        var output = Data()
        var aborted = false
        var cancelled = false
        var reachedEOF = false
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        var pollFD = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        while true {
            if Task.isCancelled || ContinuousClock.now >= deadline || output.count > 8 * 1024 * 1024 {
                cancelled = Task.isCancelled
                aborted = true
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                break
            }
            if reachedEOF {
                if !process.isRunning { break }
                usleep(2_000)
                continue
            }
            let ready = poll(&pollFD, 1, 100)
            if ready < 0 {
                aborted = true
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                break
            }
            if ready > 0 {
                var buffer = [UInt8](repeating: 0, count: 8192)
                let count = read(descriptor, &buffer, buffer.count)
                if count < 0 && errno == EINTR { continue }
                if count <= 0 { reachedEOF = true; continue }
                output.append(contentsOf: buffer.prefix(count))
            }
        }
        process.waitUntilExit()
        if cancelled { throw CancellationError() }
        guard !aborted, output.count <= 8 * 1024 * 1024 else {
            throw EjectDiskSystemError(message: "Disk operation timed out")
        }
        guard process.terminationStatus == 0 else {
            throw EjectDiskSystemError(message: failureKey(for: String(data: output, encoding: .utf8) ?? ""))
        }
        return output
    }

    /// Return only a localized category. The raw message may contain a private
    /// volume name, process name or a path on a disk.
    static func failureKey(for output: String) -> String {
        let reason = output.lowercased()
        if ["permission", "not permitted", "not authorized"].contains(where: reason.contains) {
            return "Disk permission denied"
        }
        if ["busy", "in use", "dissented", "being used"].contains(where: reason.contains) {
            return "Disk is in use"
        }
        if ["could not find disk", "no such file or directory", "not found", "no such device"].contains(where: reason.contains) {
            return "Disk changed or is protected"
        }
        return "Disk operation failed"
    }

    private static func plist(_ executable: String, _ arguments: [String]) throws -> [String: Any] {
        let data = try run(executable, arguments)
        guard let result = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw EjectDiskSystemError(message: "Disk information unavailable")
        }
        return result
    }

    private static func imagePaths() throws -> [String: Set<String>] {
        let images = try plist("/usr/bin/hdiutil", ["info", "-plist"])
        guard let imageList = images["images"] as? [[String: Any]] else {
            throw EjectDiskSystemError(message: "Disk information unavailable")
        }
        var roots: [String: Set<String>] = [:]
        for image in imageList {
            guard let path = image["image-path"] as? String, path.hasPrefix("/"),
                  image["image-encrypted"] as? Bool != true,
                  let entities = image["system-entities"] as? [[String: Any]] else { continue }
            roots[path, default: []].formUnion(entities.compactMap {
                ($0["dev-entry"] as? String).flatMap(EjectDiskInventory.wholeDisk)
            })
        }
        return roots
    }

    static func enumerate() throws -> [EjectDisk] {
        // Resolve formats before querying volume UUIDs. A deleted, encrypted or
        // inaccessible backing file cannot qualify for DMG-only ejection.
        let images = try imagePaths()
        var dmgRoots: Set<String> = []
        for (path, roots) in images {
            let format = try? plist("/usr/bin/hdiutil", ["imageinfo", "-plist", path])["Format"] as? String
            try Task.checkCancellation()
            if EjectDiskInventory.isDMGFormat(format) { dmgRoots.formUnion(roots) }
        }
        if !images.isEmpty, try imagePaths() != images {
            throw EjectDiskSystemError(message: "Disk changed or is protected")
        }
        return try EjectDiskInventory.verified(dmgRoots: dmgRoots, list: {
            try plist("/usr/sbin/diskutil", ["list", "-plist"])
        }, driveInfo: { device in
            try plist("/usr/sbin/diskutil", ["info", "-plist", device])
        })
    }

    static func eject(_ device: String) throws {
        guard EjectDiskInventory.wholeDisk(device) == device else {
            throw EjectDiskSystemError(message: "Disk information unavailable")
        }
        _ = try run("/usr/sbin/diskutil", ["eject", device])
    }
}
