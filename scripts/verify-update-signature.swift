// Checks a Sparkle EdDSA signature against a public key, the way the installed
// app will: Ed25519 over the whole file.
//
//   swift scripts/verify-update-signature.swift <SUPublicEDKey> <sparkle:edSignature> <file>
//
// sign_update --verify cannot stand in for this: it checks against the public
// half of the private key it is given, not against the key in the app.
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: verify-update-signature.swift <public key> <signature> <file>\n".utf8))
    exit(2)
}
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Error: \(message)\n".utf8))
    exit(1)
}
guard let keyData = Data(base64Encoded: arguments[1]), keyData.count == 32 else {
    fail("the public key is not 32 bytes of base64")
}
guard let signature = Data(base64Encoded: arguments[2]), signature.count == 64 else {
    fail("the signature is not 64 bytes of base64")
}
guard let file = FileManager.default.contents(atPath: arguments[3]) else {
    fail("cannot read \(arguments[3])")
}
let key: Curve25519.Signing.PublicKey
do {
    key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
} catch {
    fail("not an Ed25519 public key: \(error)")
}
guard key.isValidSignature(signature, for: file) else {
    fail("the signature of \(arguments[3]) does not match the public key")
}
print("The signature of \(arguments[3]) matches the public key.")
