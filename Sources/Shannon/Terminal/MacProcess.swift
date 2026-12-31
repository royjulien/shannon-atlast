import Darwin
import Foundation

/// A process on this Mac, by its number: what the kernel says of it. That's how a terminal knows what runs in it with
/// nothing added to your shell. Each answer is asked for anew, and is nil (or empty) once the process is gone.
struct MacProcess: Hashable, Sendable {
    let pid: pid_t

    init(_ pid: pid_t) { self.pid = pid }

    // MARK: Who it is

    /// Its program's file, "vim", as short as the kernel keeps it.
    var name: String? {
        guard pid > 0 else { return nil }
        let name = String(unsafeUninitializedCapacity: 256) { Int(max(0, proc_name(pid, $0.baseAddress, UInt32($0.count)))) }
        return name.isEmpty ? nil : name
    }

    /// What to call it. Claude Code's own install runs a file named by its version (~/.local/share/claude/versions/2.1.353),
    /// and quitting asked whether to stop "2.1.353": then it's what it was started as, "claude".
    var title: String? {
        guard let name else { return nil }
        let isVersion = name.first?.isNumber == true
        return isVersion ? arguments?.first.flatMap { $0.isEmpty ? nil : $0 } ?? name : name
    }

    /// The words it was started with, the program first and without its folder.
    var arguments: [String]? {
        guard let memory = startMemory, memory.count > 4 else { return nil }
        // How many words there are (4 bytes), the program's file, zeros up to a round address, then the words and the
        // environment, each ended by a zero.
        let count = memory.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        let words = memory.dropFirst(4).drop { $0 != 0 }.drop { $0 == 0 }
            .split(separator: 0, maxSplits: max(count, 0), omittingEmptySubsequences: false).prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
        guard let program = words.first else { return nil }
        return [URL(filePath: program).lastPathComponent] + words.dropFirst()
    }

    private var startMemory: [UInt8]? {
        guard pid > 0 else { return nil }
        var question = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&question, 3, nil, &size, nil, 0) == 0 else { return nil }
        let memory = [UInt8](unsafeUninitializedCapacity: size) { bytes, filled in
            filled = sysctl(&question, 3, bytes.baseAddress, &size, nil, 0) == 0 ? size : 0
        }
        return memory.isEmpty ? nil : memory
    }

    // MARK: Where it is

    /// The folder it works in.
    var folder: String? {
        ask(PROC_PIDVNODEPATHINFO, proc_vnodepathinfo()).map { Self.text($0.pvi_cdir.vip_path) }
    }

    private var facts: proc_bsdinfo? { ask(PROC_PIDTBSDINFO, proc_bsdinfo()) }

    /// In seconds since 1970. With the pid it says which process this is: the numbers are used again.
    var started: Double? {
        facts.map { Double($0.pbi_start_tvsec) + Double($0.pbi_start_tvusec) / 1e6 }
    }

    var parent: MacProcess? { facts.map { MacProcess(pid_t($0.pbi_ppid)) } }

    /// The group at the front of the terminal it's in, by its leader. The kernel knows it for any terminal: a tmux
    /// pane's too, which Shannon doesn't hold.
    var inFront: MacProcess? {
        facts.map { pid_t(bitPattern: $0.e_tpgid) }.flatMap { $0 > 0 ? MacProcess($0) : nil }
    }

    /// Those it started itself, that are still there.
    var children: [MacProcess] {
        let expected = Int(proc_listchildpids(pid, nil, 0))
        guard expected > 0 else { return [] }
        // Room for more: it can start some between the two calls.
        let pids = [pid_t](unsafeUninitializedCapacity: expected * 2) { room, filled in
            filled = max(0, min(room.count, Int(proc_listchildpids(pid, room.baseAddress, Int32(room.count * MemoryLayout<pid_t>.stride)))))
        }
        return pids.filter { $0 > 0 }.map(MacProcess.init)
    }

    /// The last thing it started that runs in front with it: `caffeinate`, under `claude`. By the time they started: a
    /// later one can have a lower number.
    var newestHelper: MacProcess? {
        let group = getpgid(pid)
        return children.filter { getpgid($0.pid) == group }
            .compactMap { child in child.started.map { (child, $0) } }
            .max { $0.1 < $1.1 }?.0
    }

    // MARK: What it has open

    /// The JSON files open in it, its children or theirs. An AI's own session is among them (Codex keeps its own open
    /// from the first message on).
    var openSessions: Set<String> {
        let family = [self] + children + children.flatMap(\.children)
        return Set(family.flatMap { one in
            one.open(PROX_FDTYPE_VNODE).compactMap { file in
                one.ask(PROC_PIDFDVNODEPATHINFO, about: file, vnode_fdinfowithpath()).map { Self.text($0.pvip.vip_path) }
            }
        }.filter { $0.hasSuffix(".jsonl") || $0.hasSuffix(".json") })
    }

    /// Whether all the shells a Claude left running are servers. A shell of Claude Code's own is started with a copy of
    /// your shell's settings; its other children are its tools.
    var leftOnlyServers: Bool {
        let shells = children.filter { $0.arguments?.contains { $0.contains("/shell-snapshots/") } == true }
        return !shells.isEmpty && shells.allSatisfy { $0.isServer() }
    }

    /// It, or something it started, waits for connections.
    private func isServer(levels: Int = 6) -> Bool {
        guard pid > 0, levels > 0 else { return false }
        let listens = open(PROX_FDTYPE_SOCKET).contains { socket in
            guard let info = ask(PROC_PIDFDSOCKETINFO, about: socket, socket_fdinfo())?.psi, info.soi_kind == SOCKINFO_TCP else { return false }
            return info.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
        }
        return listens || children.contains { $0.isServer(levels: levels - 1) }
    }

    /// Its open files, or its open sockets, by number.
    private func open(_ kind: Int32) -> [Int32] {
        let one = MemoryLayout<proc_fdinfo>.stride, size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard pid > 0, size > 0 else { return [] }
        let all = [proc_fdinfo](unsafeUninitializedCapacity: Int(size) / one) { room, filled in
            filled = max(0, Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, room.baseAddress, Int32(room.count * one))) / one)
        }
        return all.filter { $0.proc_fdtype == UInt32(kind) }.map(\.proc_fd)
    }

    // MARK: Asking

    /// One of the kernel's records about a process. `blank` is one to fill in; a short answer is none.
    private func ask<Record>(_ kind: Int32, _ blank: Record) -> Record? {
        guard pid > 0 else { return nil }
        return Self.filled(blank) { proc_pidinfo(pid, kind, 0, $0, $1) }
    }

    /// The same, about something it has open.
    private func ask<Record>(_ kind: Int32, about descriptor: Int32, _ blank: Record) -> Record? {
        Self.filled(blank) { proc_pidfdinfo(pid, descriptor, kind, $0, $1) }
    }

    private static func filled<Record>(_ blank: Record, by kernel: (UnsafeMutableRawPointer?, Int32) -> Int32) -> Record? {
        var record = blank
        let size = MemoryLayout<Record>.size
        let written = withUnsafeMutableBytes(of: &record) { kernel($0.baseAddress, Int32(size)) }
        return Int(written) == size ? record : nil
    }

    /// Text the kernel gives as a row of bytes ended by a zero, which Swift sees as a tuple.
    private static func text<Bytes>(_ bytes: Bytes) -> String {
        withUnsafeBytes(of: bytes) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

/// The terminal's own end of what a shell runs in.
enum Pty {
    /// The group in front of it, by its leader.
    static func inFront(_ terminal: Int32) -> MacProcess? {
        let group = terminal < 0 ? 0 : tcgetpgrp(terminal)
        return group > 0 ? MacProcess(group) : nil
    }

    /// What the shell's end is called: "/dev/ttys012".
    static func name(_ terminal: Int32) -> String? { terminal < 0 ? nil : ptsname(terminal).map { String(cString: $0) } }
}
