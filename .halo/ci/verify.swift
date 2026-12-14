import Foundation
import CryptoKit

// Always use the key trusted by the already installed Halo 3.7.9.
let keyData = Data(base64Encoded: "TWUb1Hta736VYiJykZlzHbKsQfvUMq2cQ/OOtV26qX8=")!
let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
let args = CommandLine.arguments
guard args.count == 3, let signature = Data(base64Encoded: args[2]) else { exit(2) }
let payload = try Data(contentsOf: URL(fileURLWithPath: args[1]))
guard key.isValidSignature(signature, for: payload) else {
    FileHandle.standardError.write(Data("Signature Sparkle invalide.\n".utf8))
    exit(1)
}
