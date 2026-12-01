// Makes Neovim.app the default editor for .txt, .md and .lua files.
// Usage: swift scripts/make-default.swift
import CoreServices
import Foundation

let bundleID = "local.nvim-mac" as CFString
for type in ["public.plain-text", "net.daringfireball.markdown", "org.lua.source"] {
    let status = LSSetDefaultRoleHandlerForContentType(type as CFString, .all, bundleID)
    let current = LSCopyDefaultRoleHandlerForContentType(type as CFString, .all)?.takeRetainedValue() as String? ?? "none"
    print("\(type): \(status == noErr ? "set" : "failed (\(status))") -> \(current)")
}
