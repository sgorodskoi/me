// Signs the Medical Card requirements file.
//
// Run: swift tools/medical-card/sign.swift --min-major N --seq N [--key primary|backup] [--output PATH] [--confirm]
// Env: MEDICAL_CARD_KEYCHAIN_SERVICE overrides the Keychain service name.
//
// Reads the private key from the login Keychain, signs the exact payload bytes and writes the
// envelope to apps/medical-card/requirements.json (relative to the repository root).
// Refuses a seq that is not above the seq in the current file. Prints the current minMajor and refuses a
// minMajor more than 1 above it without --confirm: the app never lowers minMajor. Never prints the private key.

import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let usage = "Usage: sign.swift --min-major N --seq N [--key primary|backup] [--output PATH] [--confirm]"

var minMajor: Int?
var seq: Int?
var account = "primary"
var outputPath: String?
var confirmed = false

var arguments = Array(CommandLine.arguments.dropFirst())
while !arguments.isEmpty {
    let flag = arguments.removeFirst()
    if flag == "--confirm" {
        confirmed = true
        continue
    }
    guard !arguments.isEmpty else { fail("Missing value for \(flag).\n\(usage)") }
    let value = arguments.removeFirst()
    switch flag {
    case "--min-major": minMajor = Int(value)
    case "--seq": seq = Int(value)
    case "--key": account = value
    case "--output": outputPath = value
    default: fail("Unknown argument \(flag).\n\(usage)")
    }
}
guard let minMajor, minMajor >= 1 else { fail("--min-major must be an integer of at least 1.\n\(usage)") }
guard let seq, seq >= 1 else { fail("--seq must be an integer of at least 1.\n\(usage)") }
guard account == "primary" || account == "backup" else { fail("--key must be primary or backup.") }

// Repository root: the parent of tools/, taken from this script's path.
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0])
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let outputURL = outputPath.map { URL(fileURLWithPath: $0) }
    ?? repoRoot.appendingPathComponent("apps/medical-card/requirements.json")

// The seq must rise with every file. Without a current file, the app's starting minMajor of 1 applies.
var currentMinMajor = 1
if let existing = try? Data(contentsOf: outputURL) {
    struct Envelope: Decodable { let payload: String }
    struct Payload: Decodable { let seq: Int; let minMajor: Int }
    guard let envelope = try? JSONDecoder().decode(Envelope.self, from: existing),
        let bytes = Data(base64Encoded: envelope.payload),
        let current = try? JSONDecoder().decode(Payload.self, from: bytes)
    else { fail("The current file \(outputURL.path) exists but cannot be read. Fix or move it first.") }
    guard seq > current.seq else { fail("seq \(seq) is not above the current seq \(current.seq).") }
    currentMinMajor = current.minMajor
    print("Current file: minMajor \(current.minMajor), seq \(current.seq)")
} else {
    print("No current file. The app starts with minMajor 1.")
}

// The app never lowers minMajor, so a typo here cannot be undone.
if minMajor > currentMinMajor + 1, !confirmed {
    fail("--min-major \(minMajor) is more than 1 above the current \(currentMinMajor). Add --confirm if this is intended.")
}
if minMajor < currentMinMajor {
    print("Note: --min-major \(minMajor) is below the current \(currentMinMajor). Devices keep \(currentMinMajor).")
}

// Read the private key from the Keychain.
let service = ProcessInfo.processInfo.environment["MEDICAL_CARD_KEYCHAIN_SERVICE"] ?? "medical-card-requirements"
let security = Process()
security.executableURL = URL(fileURLWithPath: "/usr/bin/security")
security.arguments = ["find-generic-password", "-s", service, "-a", account, "-w"]
let pipe = Pipe()
security.standardOutput = pipe
security.standardError = FileHandle.nullDevice
do { try security.run() } catch { fail("Could not run the security tool.") }
let secretData = pipe.fileHandleForReading.readDataToEndOfFile()
security.waitUntilExit()
guard security.terminationStatus == 0,
    let secretText = String(data: secretData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
    let raw = Data(base64Encoded: secretText),
    let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
else { fail("Could not read the \(account) key from the Keychain service \(service).") }

// Build and sign the payload. The signature covers these exact bytes.
let issuedAt = ISO8601DateFormatter().string(from: Date())
let payload = Data(
    #"{"format":1,"app":"medical-card","minMajor":\#(minMajor),"seq":\#(seq),"issuedAt":"\#(issuedAt)"}"#.utf8)
guard let signature = try? key.signature(for: payload) else { fail("Signing failed.") }

let file = #"{"payload":"\#(payload.base64EncodedString())","signature":"\#(signature.base64EncodedString())"}"# + "\n"
try? FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
do { try Data(file.utf8).write(to: outputURL, options: .atomic) } catch { fail("Could not write \(outputURL.path).") }
print("Wrote \(outputURL.path): minMajor \(minMajor), seq \(seq), key \(account), issuedAt \(issuedAt)")
