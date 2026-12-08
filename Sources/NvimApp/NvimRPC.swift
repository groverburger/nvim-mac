import Foundation

/// Minimal client for Neovim's msgpack-RPC API over a Unix socket (`nvim --listen <path>`).
/// Only what this app needs: opening files as buffers, reading and setting a few values.
enum NvimRPC {
    /// Open each file with `:drop` (switches to it if already open, otherwise edits it as a buffer).
    private static let openFilesLua = """
    for _, f in ipairs({...}) do vim.cmd('drop ' .. vim.fn.fnameescape(f)) end
    """

    /// Sends the request, retrying the connection briefly in case Neovim is still starting up.
    /// Returns false only if Neovim could not be reached. Call off the main thread.
    static func openFiles(_ paths: [String], socketPath: String) -> Bool {
        for _ in 0..<50 {
            if let fd = connect(to: socketPath) {
                defer { close(fd) }
                return request(fd: fd, method: "nvim_exec_lua") { msg in
                    msg.array(2); msg.string(openFilesLua)
                    msg.array(paths.count); paths.forEach { msg.string($0) }
                } != nil
            }
            usleep(100_000)
        }
        return false
    }

    /// Runs Lua code with string arguments (as `...`). Call off the main thread.
    @discardableResult
    static func execLua(_ code: String, args: [String], socketPath: String) -> Bool {
        guard let fd = connect(to: socketPath) else { return false }
        defer { close(fd) }
        return request(fd: fd, method: "nvim_exec_lua") { msg in
            msg.array(2); msg.string(code)
            msg.array(args.count); args.forEach { msg.string($0) }
        } != nil
    }

    /// Evaluates a Vimscript expression that yields a small integer. Call off the main thread.
    static func evalInt(_ expr: String, socketPath: String) -> Int? {
        guard let fd = connect(to: socketPath) else { return nil }
        defer { close(fd) }
        guard let reply = request(fd: fd, method: "nvim_eval", params: { msg in
            msg.array(1); msg.string(expr)
        }) else { return nil }
        // Expect [1, msgid, nil, <int>]
        guard reply.count >= 5, reply[0] == 0x94, reply[1] == 0x01, reply[3] == 0xC0 else { return nil }
        switch reply[4] {
        case 0x00...0x7F: return Int(reply[4])
        case 0xE0...0xFF: return Int(Int8(bitPattern: reply[4]))
        case 0xCC where reply.count >= 6: return Int(reply[5])
        case 0xD0 where reply.count >= 6: return Int(Int8(bitPattern: reply[5]))
        default: return nil
        }
    }

    private static func connect(to path: String) -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: bytes)
            buf[bytes.count] = 0
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, len) }
        }
        guard result == 0 else { close(fd); return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        return fd
    }

    /// Writes `[0, msgid, method, params]` and waits for the reply so Neovim handles the request
    /// before the connection closes. Returns the raw reply, which is empty if it was slow (e.g.
    /// Neovim is showing a prompt) — the request still counts as delivered. Nil if sending failed.
    private static func request(fd: Int32, method: String, params: (inout MsgPack) -> Void) -> [UInt8]? {
        var msg = MsgPack()
        msg.array(4); msg.uint(0); msg.uint(1); msg.string(method)
        params(&msg)

        var offset = 0
        while offset < msg.bytes.count {
            let n = msg.bytes[offset...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard n > 0 else { return nil }
            offset += n
        }
        var reply = [UInt8](repeating: 0, count: 512)
        let n = read(fd, &reply, reply.count)
        return n > 0 ? Array(reply[..<n]) : []
    }
}

/// Just enough MessagePack encoding for RPC requests made of arrays, small ints and strings.
private struct MsgPack {
    var bytes: [UInt8] = []

    mutating func uint(_ v: UInt8) {
        precondition(v < 0x80)
        bytes.append(v)
    }

    mutating func array(_ count: Int) {
        if count < 16 {
            bytes.append(0x90 | UInt8(count))
        } else {
            bytes += [0xDD] + bigEndian(UInt32(count))
        }
    }

    mutating func string(_ s: String) {
        let utf8 = Array(s.utf8)
        switch utf8.count {
        case ..<32: bytes.append(0xA0 | UInt8(utf8.count))
        case ..<0x100: bytes += [0xD9, UInt8(utf8.count)]
        case ..<0x10000: bytes += [0xDA] + bigEndian(UInt16(utf8.count))
        default: bytes += [0xDB] + bigEndian(UInt32(utf8.count))
        }
        bytes += utf8
    }

    private func bigEndian<T: FixedWidthInteger>(_ v: T) -> [UInt8] {
        withUnsafeBytes(of: v.bigEndian) { Array($0) }
    }
}
