import Foundation

/// Whether this Cra owns its data folder: no other live process holds Chromium's profile lock in it
/// (`SingletonLock`, a symbolic link to "<host>-<pid>" that Chrome's process singleton makes). Another Cra with a
/// data folder of its own (a test copy with CRA_DATA_DIR, while the installed Cra runs) doesn't count: launch
/// migrations of this folder (extension copies, staged imports, removed profiles) need only the folder to be free
/// (GitHub #299's unpacked-extension-copy failed locally because any running Cra counted).
public enum DataFolderOwner {
    /// Only a PID on this machine can be activated or asked to quit. A remote
    /// lock with a coincidentally matching PID must never target a local app.
    public static func localPID(lockTarget: String?, host: String) -> Int32? {
        guard !host.isEmpty, let target = lockTarget,
              let dash = target.lastIndex(of: "-"), target[..<dash] == host else { return nil }
        let digits = target[target.index(after: dash)...]
        guard let pid = Int32(digits), pid > 0, String(pid) == digits else { return nil }
        return pid
    }

    /// `lockTarget`: where `SingletonLock` points, nil without one. `host`: this Mac's host name. `isAlive`: whether
    /// a process id runs. A lock from another host, or one this can't read, counts as held.
    public static func isFree(lockTarget: String?, host: String, me: Int32, isAlive: (Int32) -> Bool) -> Bool {
        guard lockTarget != nil else { return true }
        guard let pid = localPID(lockTarget: lockTarget, host: host) else { return false }
        return pid == me || !isAlive(pid)
    }
}
