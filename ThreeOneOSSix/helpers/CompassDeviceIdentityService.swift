import CryptoKit
import Foundation
import UIKit

protocol CompassDeviceIdentityProviding {
    func deviceIdentifier() -> String
    func enrolledHardwareUDID() -> String?
    func saveEnrolledHardwareUDID(_ udid: String)
    func publicKeyHex() throws -> String
    func sign(canonicalMessage: String) throws -> String
    var deviceName: String { get }
    var deviceModel: String { get }
    var osVersion: String { get }
}

final class CompassDeviceIdentityService: CompassDeviceIdentityProviding {
    private static let hardwareUDIDAccount = "com.compass.hardware_udid"
    private static let deviceIdentifierAccount = "com.compass.device_identifier"
    private static let deviceP256KeyAccount = "com.compass.device_p256_key"

    private let keychain: KeychainStoring

    init(keychain: KeychainStoring) {
        self.keychain = keychain
    }

    var deviceName: String {
        AppInfo.displayMachineName
    }

    var deviceModel: String {
        AppInfo.displayMachineName
    }

    var osVersion: String {
        "iOS \(AppInfo.osVersion)"
    }

    func enrolledHardwareUDID() -> String? {
        keychain.readString(account: Self.hardwareUDIDAccount)
    }

    func saveEnrolledHardwareUDID(_ udid: String) {
        let clean = udid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return }
        try? keychain.writeString(clean, account: Self.hardwareUDIDAccount)
    }

    func deviceIdentifier() -> String {
        if let enrolled = enrolledHardwareUDID() {
            return enrolled
        }
        if let stored = keychain.readString(account: Self.deviceIdentifierAccount) {
            return stored
        }
        let generated = buildStableFingerprint()
        try? keychain.writeString(generated, account: Self.deviceIdentifierAccount)
        return generated
    }

    func publicKeyHex() throws -> String {
        let privateKey = try loadOrCreateP256PrivateKey()
        return privateKey.publicKey.x963Representation
            .map { String(format: "%02x", $0) }
            .joined()
    }

    func sign(canonicalMessage: String) throws -> String {
        let privateKey = try loadOrCreateP256PrivateKey()
        guard let messageData = canonicalMessage.data(using: .utf8) else {
            throw CompassAuthError.signingFailed
        }
        do {
            let signature = try privateKey.signature(for: messageData)
            return signature.rawRepresentation
                .map { String(format: "%02x", $0) }
                .joined()
        } catch {
            throw CompassAuthError.signingFailed
        }
    }

    private func loadOrCreateP256PrivateKey() throws -> P256.Signing.PrivateKey {
        if let existing = try? keychain.readData(account: Self.deviceP256KeyAccount),
           let key = try? P256.Signing.PrivateKey(rawRepresentation: existing) {
            return key
        }
        let newKey = P256.Signing.PrivateKey()
        do {
            try keychain.writeData(newKey.rawRepresentation, account: Self.deviceP256KeyAccount)
        } catch {
            throw CompassAuthError.keyGenerationFailed
        }
        return newKey
    }

    private func buildStableFingerprint() -> String {
        let vendor = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        let model = AppInfo.machineName
        let totalDisk = totalDiskBytes()
        let totalRAM = ProcessInfo.processInfo.physicalMemory
        let raw = "\(vendor)|\(model)|\(totalDisk)|\(totalRAM)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func totalDiskBytes() -> UInt64 {
        guard let attrs = try? FileManager.default.attributesOfFileSystem(
            forPath: NSHomeDirectory()
        ), let total = attrs[.systemSize] as? UInt64 else {
            return 0
        }
        return total
    }
}
