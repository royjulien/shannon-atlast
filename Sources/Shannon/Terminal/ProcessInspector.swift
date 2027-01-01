import Darwin
import Foundation
import ShannonCore

/// libproc helpers to learn what a shell is doing without shell integration.
enum ProcessInspector {
    /// The files a process and its children have open, by path: the AI's own session file among them
    /// (Codex keeps its rollout open from its first message on).
    static func openFiles(ofTree pid: pid_t) -> Set<String> {
        var out = Set<String>()
        for p in [pid] + children(of: pid) + children(of: pid).flatMap(children(of:)) where p > 0 {
            let bytes = proc_pidinfo(p, PROC_PIDLISTFDS, 0, nil, 0)
            guard bytes > 0 else { continue }
            let count = Int(bytes) / MemoryLayout<proc_fdinfo>.stride
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: count)
            let got = fds.withUnsafeMutableBytes { proc_pidinfo(p, PROC_PIDLISTFDS, 0, $0.baseAddress, bytes) }
            for fd in fds.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                var info = vnode_fdinfowithpath()
                let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
                guard proc_pidfdinfo(p, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { continue }
                let path = withUnsafePointer(to: &info.pvip.vip_path) {
                    $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
                }
                if AISessionMatch.mayBeSession(path) { out.insert(path) }
            }
        }
        return out
    }

    /// The commands a Claude runs or left running: it starts each in a shell with a snapshot of yours. Its other children
    /// are its tools.
    static func claudeShells(_ claude: pid_t) -> [pid_t] { children(of: claude).filter(isClaudeShell) }

    static func isClaudeShell(_ pid: pid_t) -> Bool { arguments(of: pid)?.contains { $0.contains("/shell-snapshots/") } == true }

    /// A process and all it started, itself first.
    static func family(of pid: pid_t, depth: Int = 0) -> [pid_t] {
        guard pid > 0, depth < 12 else { return [] }
        return [pid] + children(of: pid).flatMap { family(of: $0, depth: depth + 1) }
    }

    /// The processor time it has used, in nanoseconds.
    static func work(of pid: pid_t) -> UInt64 {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return 0 }
        // Counted in the processor's own ticks.
        return UInt64(Double(info.pti_total_user + info.pti_total_system) * Self.tick)
    }
    private static let tick: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(max(1, base.denom))
    }()

    /// The file it prints to.
    static func standardOutput(of pid: pid_t) -> String? {
        var info = vnode_fdinfowithpath()
        let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        guard proc_pidfdinfo(pid, 1, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { return nil }
        let path = withUnsafePointer(to: &info.pvip.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty ? nil : path
    }

    /// It listens for connections, or has one: to another computer, or to a program by its address on this Mac (Docker).
    static func talks(_ pid: pid_t) -> Bool {
        sockets(of: pid).contains { info in
            switch Int(info.psi.soi_kind) {
            case SOCKINFO_TCP: info.psi.soi_proto.pri_tcp.tcpsi_state != Int32(TSI_S_CLOSED)
            case SOCKINFO_IN: info.psi.soi_proto.pri_in.insi_fport != 0
            case SOCKINFO_UN: withUnsafeBytes(of: info.psi.soi_proto.pri_un.unsi_caddr.ua_sun.sun_path) { $0.first != 0 }
            default: false
            }
        }
    }

    private static func sockets(of pid: pid_t) -> [socket_fdinfo] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride)
        let got = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, bytes) }
        return fds.prefix(max(0, Int(got)) / MemoryLayout<proc_fdinfo>.stride).compactMap { fd in
            guard fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { return nil }
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            return proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size ? info : nil
        }
    }

    /// A process, or one it started, listens on a TCP port.
    static func listens(_ pid: pid_t, depth: Int = 0) -> Bool {
        guard pid > 0, depth < 6 else { return false }
        if sockets(of: pid).contains(where: { $0.psi.soi_kind == Int32(SOCKINFO_TCP) && $0.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) }) { return true }
        return children(of: pid).contains { listens($0, depth: depth + 1) }
    }

    /// Current working directory of a process.
    static func cwd(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }

    /// Short executable name of a process ("vim", "ssh", "zsh").
    static func name(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(cString: buf)
    }

    /// What to call a running program: its name, or, when its file is named by its version (Claude Code's own
    /// install runs ~/.local/share/claude/versions/2.1.353), the name it was started by ("claude"). Quitting
    /// asked whether to stop "2.1.353".
    static func commandName(of pid: pid_t) -> String? {
        guard let name = name(of: pid) else { return nil }
        guard name.first?.isNumber == true, let first = arguments(of: pid)?.first else { return name }
        let started = (first as NSString).lastPathComponent
        return started.isEmpty ? name : started
    }

    /// The file a process runs, as the kernel knows it: `arguments` has only its name.
    static func executable(of pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard pid > 0, proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(cString: buf)
    }

    /// Process group currently in the foreground of the pty (the running command).
    static func foregroundGroup(ptyFD: Int32) -> pid_t? {
        guard ptyFD >= 0 else { return nil }
        let pgid = tcgetpgrp(ptyFD)
        return pgid > 0 ? pgid : nil
    }

    /// Foreground process group of the terminal a process belongs to, from the kernel's
    /// view of it (works for ttys we don't hold, e.g. a tmux pane's).
    static func terminalForegroundGroup(of pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let pgid = pid_t(bitPattern: info.e_tpgid)
        return pgid > 0 ? pgid : nil
    }

    static func parent(of pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return pid_t(info.pbi_ppid)
    }

    /// Direct children of a process.
    static func children(of pid: pid_t) -> [pid_t] {
        let count = proc_listchildpids(pid, nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) * 2)
        let n = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return n > 0 ? pids.prefix(Int(n)).filter { $0 > 0 } : []
    }

    /// Slave tty of a pty master, e.g. "/dev/ttys012".
    static func ttyName(ptyMaster fd: Int32) -> String? {
        guard fd >= 0, let name = ptsname(fd) else { return nil }
        return String(cString: name)
    }

    /// Full argv of a process, e.g. ["claude", "--dangerously-skip-permissions"]
    /// (argv[0] shortened to its last path component).
    static func arguments(of pid: pid_t) -> [String]? {
        guard pid > 0 else { return nil }
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        // Layout: argc (int32), exec path, NUL padding, argv[0..argc-1], env...
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        var i = MemoryLayout<Int32>.size
        while i < size, buf[i] != 0 { i += 1 }  // skip exec path
        while i < size, buf[i] == 0 { i += 1 }  // skip padding
        var args: [String] = []
        while args.count < argc, i < size {
            let start = i
            while i < size, buf[i] != 0 { i += 1 }
            args.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1
        }
        guard !args.isEmpty else { return nil }
        args[0] = (args[0] as NSString).lastPathComponent
        return args
    }

    /// Youngest process in the foreground group that is a direct child of the
    /// group leader, e.g. `caffeinate` under `claude`, as Terminal.app shows it.
    static func newestChild(ofLeader leader: pid_t) -> pid_t? {
        let count = proc_listchildpids(leader, nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) * 2)
        let n = proc_listchildpids(leader, &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return nil }
        let pgid = getpgid(leader)
        // Newest by start time, not by pid: pids wrap around.
        return pids.prefix(Int(n))
            .filter { $0 > 0 && getpgid($0) == pgid && name(of: $0) != "atlast-mcp" } // ours, for the browser: not what it does
            .compactMap { pid in startTime(of: pid).map { (pid, $0) } }
            .max { $0.1 < $1.1 }?.0
    }

    static func startTime(of pid: pid_t) -> Double? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
    }
}
