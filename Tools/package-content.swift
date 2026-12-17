#!/usr/bin/env swift
import CryptoKit
import Foundation

// Usage: swift Tools/package-content.swift KEY_FILE PAYLOAD_JSON OUTPUT_JSON
// Generate a private key once with --generate-key KEY_FILE. Keep that file outside Git.
let args = CommandLine.arguments
if args.count == 3 && args[1] == "--generate-key" {
    let url = URL(fileURLWithPath: args[2])
    guard !FileManager.default.fileExists(atPath: url.path) else { fatalError("Refusing to replace an existing signing key.") }
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    print("publicKey: \(key.publicKey.rawRepresentation.base64EncodedString())")
} else if args.count == 4 {
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: URL(fileURLWithPath: args[1])))
    let payload = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    _ = try JSONSerialization.jsonObject(with: payload)
    let envelope = ["payload": payload.base64EncodedString(), "signature": try key.signature(for: payload).base64EncodedString()]
    try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .prettyPrinted])
        .write(to: URL(fileURLWithPath: args[3]), options: .atomic)
    print("publicKey: \(key.publicKey.rawRepresentation.base64EncodedString())")
} else {
    fputs("Usage: swift Tools/package-content.swift KEY_FILE PAYLOAD_JSON OUTPUT_JSON\n       swift Tools/package-content.swift --generate-key KEY_FILE\n", stderr)
    exit(1)
}
