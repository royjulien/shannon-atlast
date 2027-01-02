import Foundation

/// Pages that didn't load, and why: kept in a small file (the site, the error, when; never the full address), so
/// "it sometimes says it's disconnected" can be looked into after the fact.
enum LoadFailures {
    /// Errors from a network that blinked rather than a site that's down: worth trying again by itself.
    static func isPassing(_ error: NSError) -> Bool {
        guard error.domain == NSURLErrorDomain else { return false }
        return [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
                NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed, NSURLErrorCannotFindHost,
                NSURLErrorSecureConnectionFailed].contains(error.code)
    }

    static let file = Atlast.support.appending(path: "load-failures.log")

    static func note(url: URL, error: NSError) {
        SmallLog.add("\(url.host() ?? "-") \(error.domain) \(error.code) \(error.localizedDescription)", to: file)
    }
}

/// A file of lines, each with its time, that starts over when it gets long.
enum SmallLog {
    static func add(_ words: String, to file: URL) {
        let line = "\(ISO8601DateFormatter().string(from: .now)) \(words)\n"
        let path = file.path
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            if let attributes = try? fm.attributesOfItem(atPath: path), (attributes[.size] as? Int ?? 0) > 200_000 {
                try? fm.removeItem(atPath: path)
            }
            if let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
            } else {
                fm.createFile(atPath: path, contents: Data(line.utf8))
            }
        }
    }
}
