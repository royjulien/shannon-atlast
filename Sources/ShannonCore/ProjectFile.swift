import Foundation

/// Reading a project's file by its name, for what Shannon shows or sends of it. A project can come from anyone, and a
/// name in it can be a link to a file of yours elsewhere (a key, say), or to a device that never ends.
public enum ProjectFile {
    /// The file's contents, when it's a plain file really in the project, no longer than `most` bytes.
    public static func read(_ path: String, in root: String, most: Int = 5_000_000) -> Data? {
        guard let real = real(root), let file = Self.real(root + "/" + path), file.hasPrefix(real == "/" ? "/" : real + "/") else { return nil }
        let fd = open(file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var about = stat()
        guard fstat(fd, &about) == 0, about.st_mode & S_IFMT == S_IFREG, about.st_size <= most else { return nil }
        return try? handle.read(upToCount: most) ?? Data()
    }

    public static func text(_ path: String, in root: String, most: Int = 5_000_000) -> String? {
        read(path, in: root, most: most).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func real(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
