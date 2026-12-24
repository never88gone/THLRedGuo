import Foundation

enum HongguoNativeSigningConfig {
    static let trustedSourceSHA256s: Set<String> = []

    private static let mask: [UInt8] = []
    private static let maskedId: [UInt8] = []
    private static let maskedMaterial: [UInt8] = []

    static func current() -> (id: String, material: String)? {
        guard !mask.isEmpty, !maskedId.isEmpty, !maskedMaterial.isEmpty else {
            return nil
        }
        return (
            id: Data(unmask(maskedId)).base64EncodedString(),
            material: Data(unmask(maskedMaterial)).base64EncodedString()
        )
    }

    private static func unmask(_ encoded: [UInt8]) -> [UInt8] {
        encoded.enumerated().map { index, byte in
            byte ^ mask[index % mask.count]
        }
    }
}
