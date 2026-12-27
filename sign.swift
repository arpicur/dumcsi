// sign – Dumcsi release signing tool (Ed25519, CryptoKit).
//   sign genkey <keyfile>        create a new private key (base64) and print the public key
//   sign pubkey <keyfile>        print the public key (base64) for Info.plist DUPublicKey
//   sign sign <keyfile> <file>   print the base64 signature of <file>
//   <keyfile> "-" reads the key from stdin
import CryptoKit
import Foundation

func die(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }
let a = CommandLine.arguments
guard a.count >= 3 else { die("usage: sign genkey|pubkey <keyfile> | sign <keyfile> <file>") }
let keyURL = URL(fileURLWithPath: a[2])

func loadKey() -> Curve25519.Signing.PrivateKey {
    // "-" = key on stdin (from the macOS Keychain via release.sh), so it never has to be a file
    let raw = a[2] == "-" ? String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8)
                          : try? String(contentsOf: keyURL, encoding: .utf8)
    guard let s = raw,
          let d = Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines)),
          let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { die("cannot read key: \(keyURL.path)") }
    return k
}

switch a[1] {
case "genkey":
    if FileManager.default.fileExists(atPath: keyURL.path) { die("key already exists: \(keyURL.path)") }
    let k = Curve25519.Signing.PrivateKey()
    try? FileManager.default.createDirectory(at: keyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: keyURL.path, contents: k.rawRepresentation.base64EncodedString().data(using: .utf8),
                                   attributes: [.posixPermissions: 0o600])
    print(k.publicKey.rawRepresentation.base64EncodedString())
case "pubkey":
    print(loadKey().publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard a.count >= 4, let data = try? Data(contentsOf: URL(fileURLWithPath: a[3])) else { die("cannot read file") }
    let k = loadKey()   // once: stdin can be read only once
    let sig = try! k.signature(for: data)
    guard k.publicKey.isValidSignature(sig, for: data) else { die("self-check failed") }
    print(sig.base64EncodedString())
default:
    die("unknown command")
}
