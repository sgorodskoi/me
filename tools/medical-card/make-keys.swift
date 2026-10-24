// Creates the two Ed25519 signing key pairs for the Medical Card requirements file.
// Stores each private key (base64, raw) in the login Keychain as a generic password.
// Prints only the two public keys (base64, raw). Never prints a private key.
//
// Run: swift tools/medical-card/make-keys.swift
// Env: MEDICAL_CARD_KEYCHAIN_SERVICE overrides the Keychain service name.

import CryptoKit
import Foundation
import Security

let service = ProcessInfo.processInfo.environment["MEDICAL_CARD_KEYCHAIN_SERVICE"] ?? "medical-card-requirements"
let accounts = ["primary", "backup"]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func exists(account: String) -> Bool {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
    ]
    return SecItemCopyMatching(query as CFDictionary, nil) != errSecItemNotFound
}

// Never overwrite an existing key: a replaced key would invalidate every shipped app.
for account in accounts where exists(account: account) {
    fail("Keychain item \(service)/\(account) already exists. Refusing to overwrite it.")
}

var publicKeys: [(String, String)] = []
for account in accounts {
    let key = Curve25519.Signing.PrivateKey()
    let secret = key.rawRepresentation.base64EncodedString()
    let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecValueData as String: Data(secret.utf8),
    ]
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { fail("Could not store \(account) key in the Keychain (status \(status)).") }
    publicKeys.append((account, key.publicKey.rawRepresentation.base64EncodedString()))
}

for (account, publicKey) in publicKeys {
    print("\(account) public key: \(publicKey)")
}
