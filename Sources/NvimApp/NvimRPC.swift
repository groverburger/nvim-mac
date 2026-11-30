import Foundation

/// Minimal client for Neovim's msgpack-RPC API over a Unix socket (`nvim --listen <path>`).
/// Only what this app needs: asking a running Neovim to open files as buffers.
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
                return request(fd: fd, method: "nvim_exec_lua", code: openFilesLua, args: paths)
            }
            usleep(100_000)
        }
        return false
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

    /// Writes `[0, msgid, method, [code, [args…]]]` and waits for the reply so Neovim handles the
    /// request before the connection closes. A slow reply (e.g. Neovim is showing a prompt) still
    /// counts as delivered.
    private static func request(fd: Int32, method: String, code: String, args: [String]) -> Bool {
        var msg = MsgPack()
        msg.array(4); msg.uint(0); msg.uint(1); msg.string(method)
        msg.array(2); msg.string(code)
        msg.array(args.count); args.forEach { msg.string($0) }

        var offset = 0
        while offset < msg.bytes.count {
            let n = msg.bytes[offset...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard n > 0 else { return false }
            offset += n
        }
        var reply = [UInt8](repeating: 0, count: 512)
        _ = read(fd, &reply, reply.count)
        return true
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
