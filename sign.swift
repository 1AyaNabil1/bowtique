// Signs a release so installed copies accept it: swift sign.swift <version> <zip> > update.json
// The private key stays on this Mac, outside the repo. Without it, nobody can publish an update, including you, so back it up.
import CryptoKit
import Foundation

let file = URL.applicationSupportDirectory.appending(path: "Bowtique Release/signing.key"), a = CommandLine.arguments
let key: Curve25519.Signing.PrivateKey
if let d = try? Data(contentsOf: file) { key = try .init(rawRepresentation: d) } else {
    guard a.count == 2, a[1] == "--new-key" else { fatalError("No signing key at \(file.path). Restore your backup, or make the first one with --new-key.") }
    key = .init()
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard FileManager.default.createFile(atPath: file.path, contents: key.rawRepresentation, attributes: [.posixPermissions: 0o600]) else { fatalError("Couldn't save the key") }
}
if a.count == 3 {
    let sum = SHA256.hash(data: try Data(contentsOf: URL(filePath: a[2]))).map { String(format: "%02x", $0) }.joined()
    let sig = try key.signature(for: Data("bowtique\n\(a[1])\n\(sum)".utf8)).base64EncodedString()
    print("{\"version\":\"\(a[1])\",\"sha256\":\"\(sum)\",\"signature\":\"\(sig)\"}")
} else { print(key.publicKey.rawRepresentation.base64EncodedString()) }
