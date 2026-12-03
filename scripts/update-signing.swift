// Khoá Ed25519 ký bản cập nhật ClaudeHop (thay cho Developer ID mà app không có).
// Khoá bí mật chỉ nằm trong Keychain của người phát hành; khoá công khai ghi vào
// Resources/UpdatePublicKey.txt và được build-app.sh nhúng vào Info.plist (CHUpdatePublicKey).
//
//   swift scripts/update-signing.swift generate      tạo khoá (một lần), in khoá công khai
//   swift scripts/update-signing.swift public-key    in khoá công khai
//   swift scripts/update-signing.swift sign <file>   in chữ ký base64 của file
import CryptoKit
import Foundation

let service = "ClaudeHop update signing key"
let account = "ed25519"

func security(_ arguments: [String]) -> (Int32, String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try! process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

func loadKey() -> Curve25519.Signing.PrivateKey? {
    let (status, text) = security(["find-generic-password", "-s", service, "-a", account, "-w"])
    guard status == 0, let raw = Data(base64Encoded: text) else { return nil }
    return try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "generate":
    if let key = loadKey() {
        print(key.publicKey.rawRepresentation.base64EncodedString())
        exit(0)
    }
    let key = Curve25519.Signing.PrivateKey()
    let (status, _) = security(["add-generic-password", "-s", service, "-a", account,
                                "-w", key.rawRepresentation.base64EncodedString(), "-T", ""])
    guard status == 0 else { fail("could not store the key in the login keychain") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "public-key":
    guard let key = loadKey() else { fail("no signing key; run: swift scripts/update-signing.swift generate") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard args.count == 2, let path = args.last else { fail("usage: sign <file>") }
    guard let key = loadKey() else { fail("no signing key; run: swift scripts/update-signing.swift generate") }
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    print(try! key.signature(for: data).base64EncodedString())
default:
    fail("usage: update-signing.swift generate | public-key | sign <file>")
}
