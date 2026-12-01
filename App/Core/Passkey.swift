import Foundation
import LocalAuthentication
import Security

/// Device-bound passkey: a P-256 key made inside the Secure Enclave, usable only after Face ID or the passcode.
/// The private key can't be exported, backed up or copied off this iPhone. The server only ever sees the
/// public key and signatures over its own single-use challenges, bound to its host name.
///
/// (iCloud-synced passkeys need a paid Apple developer team and Associated Domains, which a sideloaded app
/// can't have. This gives the same protection without that dependency.)
enum Passkey {
    struct Info: Codable, Equatable {
        let credentialID: String
        let username: String
        let createdAt: Date
    }

    enum Failure: Error {
        case unavailable       // no Secure Enclave or no passcode set
        case cancelled
        case failed
    }

    private static func tag(_ t: Target) -> Data { Data("com.kyle.ombremote.passkey.\(t.rawValue)".utf8) }
    private static func infoKey(_ t: Target) -> String { "passkey.\(t.rawValue)" }

    static func info(_ t: Target) -> Info? {
        guard let data = UserDefaults.standard.data(forKey: infoKey(t)) else { return nil }
        return try? JSONDecoder().decode(Info.self, from: data)
    }

    static func saveInfo(_ info: Info, _ t: Target) {
        if let data = try? JSONEncoder().encode(info) { UserDefaults.standard.set(data, forKey: infoKey(t)) }
    }

    static var available: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// One Face ID check that can then sign for both servers without asking again.
    static func authenticate(reason: String) async throws -> LAContext {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Use Passcode"
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { throw Failure.unavailable }
        do {
            _ = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch let e as LAError where e.code == .userCancel || e.code == .appCancel || e.code == .systemCancel {
            throw Failure.cancelled
        } catch {
            throw Failure.failed
        }
        return ctx
    }

    /// Makes a fresh key for this server, replacing any old one. Returns (credential id, X9.63 public key).
    static func create(_ t: Target) throws -> (String, Data) {
        remove(t)
        var err: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                                                           [.privateKeyUsage, .userPresence], &err) else {
            throw Failure.unavailable
        }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tag(t),
                kSecAttrAccessControl as String: access,
            ] as [String: Any],
        ]
        guard let key = SecKeyCreateRandomKey(attrs as CFDictionary, &err),
              let pub = SecKeyCopyPublicKey(key),
              let raw = SecKeyCopyExternalRepresentation(pub, &err) as Data?, raw.count == 65 else {
            throw Failure.unavailable
        }
        return (UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: ""), raw)
    }

    /// Signs with the Secure Enclave key, reusing an already-authenticated context.
    static func sign(_ t: Target, _ message: Data, context: LAContext) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag(t),
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecReturnRef as String: true,
            kSecUseAuthenticationContext as String: context,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let item else { throw Failure.failed }
        let key = item as! SecKey
        var err: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(key, .ecdsaSignatureMessageX962SHA256, message as CFData, &err) as Data? else {
            throw Failure.failed
        }
        return sig
    }

    static func remove(_ t: Target) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag(t),
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: infoKey(t))
    }

    /// Must match backend/passkeys/service.py signed_message().
    static func message(purpose: String, host: String, challenge: String) -> Data {
        Data("omb-passkey-v1\n\(purpose)\n\(host.lowercased())\n\(challenge)".utf8)
    }

    static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
