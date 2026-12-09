import CommonCrypto
import CryptoKit
import Foundation

/// Pure-Swift NetEase Cloud Music `weapi` & `eapi` cryptographic request signer.
/// Uses Apple CommonCrypto (AES-128-CBC / AES-128-ECB) and pure-Swift BigInt RSA modular exponentiation
/// so zero third-party C libraries are needed for GitHub Actions arm64 builds.
public enum NetEaseCrypto {
    private static let iv = Data("0102030405060708".utf8)
    private static let presetKey = Data("0CoJUm6Qyw8W8jud".utf8)
    private static let eapiKey = Data("e82ckenh8dichen8".utf8)
    private static let base62 = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    // Official NetEase web RSA public modulus (1024-bit hex) & exponent (0x010001)
    private static let rsaModulusHex =
        "00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725" +
        "152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312" +
        "ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424" +
        "d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7"

    public struct WeapiPayload: Equatable, Sendable {
        public let params: String
        public let encSecKey: String
    }

    /// Encrypts a JSON dictionary into NetEase `weapi` form fields (`params`, `encSecKey`).
    public static func encryptWeapi(jsonObject: [String: Any], secretKeyOverride: Data? = nil) -> WeapiPayload? {
        guard let jsonData = try? JSONSerialization.data(withJSONObject: jsonObject, options: []),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            return nil
        }

        let secretKey: Data
        if let override = secretKeyOverride, override.count == 16 {
            secretKey = override
        } else {
            var bytes = [UInt8]()
            bytes.reserveCapacity(16)
            for _ in 0..<16 {
                let ch = base62[Int.random(in: 0..<base62.count)]
                bytes.append(ch.asciiValue ?? 65)
            }
            secretKey = Data(bytes)
        }

        guard let firstCipher = aes128CBC(data: Data(jsonString.utf8), key: presetKey, iv: iv)?.base64EncodedString(),
              let secondCipher = aes128CBC(data: Data(firstCipher.utf8), key: secretKey, iv: iv)?.base64EncodedString() else {
            return nil
        }

        let reversedSecret = Data(secretKey.reversed())
        let encSecKey = rsaNoPaddingEncrypt(data: reversedSecret, modulusHex: rsaModulusHex, exponent: 0x010001)
        return WeapiPayload(params: secondCipher, encSecKey: encSecKey)
    }

    /// Encrypts a NetEase `eapi` request (`url` like `/api/song/enhance/player/url/v1`).
    public static func encryptEapi(url: String, jsonObject: [String: Any]) -> String? {
        guard let jsonData = try? JSONSerialization.data(withJSONObject: jsonObject, options: []),
              let text = String(data: jsonData, encoding: .utf8) else {
            return nil
        }
        let message = "nobody\(url)use\(text)md5forencrypt"
        let digest = md5Hex(message)
        let payload = "\(url)-36cd479b6b5-\(text)-36cd479b6b5-\(digest)"
        guard let cipher = aes128ECB(data: Data(payload.utf8), key: eapiKey, encrypt: true) else {
            return nil
        }
        return cipher.map { String(format: "%02X", $0) }.joined()
    }

    /// Decrypts a NetEase `eapi` encrypted binary response.
    public static func decryptEapi(data: Data) -> Data? {
        aes128ECB(data: data, key: eapiKey, encrypt: false)
    }

    /// URL form-encodes key/value pairs for `application/x-www-form-urlencoded`.
    public static func formEncode(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        let encoded = pairs.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    // MARK: - AES Helpers

    static func aes128CBC(data: Data, key: Data, iv: Data) -> Data? {
        let outLength = data.count + kCCBlockSizeAES128
        var outBytes = [UInt8](repeating: 0, count: outLength)
        var numBytesEncrypted: size_t = 0

        let status = data.withUnsafeBytes { dataPtr in
            key.withUnsafeBytes { keyPtr in
                iv.withUnsafeBytes { ivPtr in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyPtr.baseAddress, kCCKeySizeAES128,
                        ivPtr.baseAddress,
                        dataPtr.baseAddress, data.count,
                        &outBytes, outLength,
                        &numBytesEncrypted
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(bytes: outBytes, count: numBytesEncrypted)
    }

    static func aes128ECB(data: Data, key: Data, encrypt: Bool) -> Data? {
        let outLength = data.count + kCCBlockSizeAES128
        var outBytes = [UInt8](repeating: 0, count: outLength)
        var numBytesProcessed: size_t = 0

        let status = data.withUnsafeBytes { dataPtr in
            key.withUnsafeBytes { keyPtr in
                CCCrypt(
                    CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
                    keyPtr.baseAddress, kCCKeySizeAES128,
                    nil,
                    dataPtr.baseAddress, data.count,
                    &outBytes, outLength,
                    &numBytesProcessed
                )
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(bytes: outBytes, count: numBytesProcessed)
    }

    static func md5Hex(_ string: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Pure Swift BigUInt RSA (No Padding, matches NetEase web client)

    static func rsaNoPaddingEncrypt(data: Data, modulusHex: String, exponent: UInt32) -> String {
        let mod = BigUInt(hex: modulusHex)
        let base = BigUInt(bytes: Array(data))
        let result = BigUInt.modPow(base: base, exponent: exponent, modulus: mod)
        let hex = result.toHex()
        if hex.count < 256 {
            return String(repeating: "0", count: 256 - hex.count) + hex
        }
        return hex
    }
}

/// Minimal unsigned arbitrary-precision integer (base 2^32 limbs, little-endian) for 1024-bit RSA modPow.
struct BigUInt {
    var limbs: [UInt32]

    init(_ value: UInt32 = 0) {
        self.limbs = value == 0 ? [] : [value]
    }

    init(bytes: [UInt8]) {
        var result = BigUInt(0)
        for byte in bytes {
            result = result.shiftedLeft(by: 8)
            result = result.adding(UInt32(byte))
        }
        self = result
    }

    init(hex: String) {
        let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        var bytes: [UInt8] = []
        let padded = clean.count % 2 == 1 ? "0" + clean : clean
        var idx = padded.startIndex
        while idx < padded.endIndex {
            let next = padded.index(idx, offsetBy: 2)
            let byte = UInt8(padded[idx..<next], radix: 16) ?? 0
            bytes.append(byte)
            idx = next
        }
        self.init(bytes: bytes)
    }

    var isZero: Bool { limbs.isEmpty }

    mutating func normalize() {
        while limbs.last == 0 { limbs.removeLast() }
    }

    var bitWidth: Int {
        guard let last = limbs.last else { return 0 }
        return (limbs.count - 1) * 32 + (32 - last.leadingZeroBitCount)
    }

    func bit(at index: Int) -> Bool {
        let limbIndex = index / 32
        guard limbIndex < limbs.count else { return false }
        return (limbs[limbIndex] >> (index % 32)) & 1 == 1
    }

    mutating func setBit(at index: Int) {
        let limbIndex = index / 32
        if limbIndex >= limbs.count {
            limbs.append(contentsOf: repeatElement(0, count: limbIndex - limbs.count + 1))
        }
        limbs[limbIndex] |= (1 << (index % 32))
    }

    func compare(_ other: BigUInt) -> Int {
        if limbs.count != other.limbs.count {
            return limbs.count < other.limbs.count ? -1 : 1
        }
        for i in stride(from: limbs.count - 1, through: 0, by: -1) {
            if limbs[i] != other.limbs[i] {
                return limbs[i] < other.limbs[i] ? -1 : 1
            }
        }
        return 0
    }

    func adding(_ small: UInt32) -> BigUInt {
        var res = self
        var carry: UInt64 = UInt64(small)
        var i = 0
        while carry > 0 {
            if i == res.limbs.count { res.limbs.append(0) }
            let sum = UInt64(res.limbs[i]) + carry
            res.limbs[i] = UInt32(truncatingIfNeeded: sum)
            carry = sum >> 32
            i += 1
        }
        res.normalize()
        return res
    }

    func subtracting(_ other: BigUInt) -> BigUInt {
        var res = self
        var borrow: Int64 = 0
        for i in 0..<res.limbs.count {
            let a = Int64(res.limbs[i])
            let b = i < other.limbs.count ? Int64(other.limbs[i]) : 0
            var diff = a - b - borrow
            if diff < 0 {
                diff += (Int64(1) << 32)
                borrow = 1
            } else {
                borrow = 0
            }
            res.limbs[i] = UInt32(truncatingIfNeeded: diff)
        }
        res.normalize()
        return res
    }

    func shiftedLeft(by bits: Int) -> BigUInt {
        guard !isZero, bits > 0 else { return self }
        let wordShift = bits / 32
        let bitShift = bits % 32
        var out = [UInt32](repeating: 0, count: limbs.count + wordShift + 1)
        var carry: UInt32 = 0
        for i in 0..<limbs.count {
            let val = limbs[i]
            out[i + wordShift] = (val << bitShift) | carry
            carry = bitShift == 0 ? 0 : (val >> (32 - bitShift))
        }
        if carry > 0 { out[limbs.count + wordShift] = carry }
        var res = BigUInt()
        res.limbs = out
        res.normalize()
        return res
    }

    static func multiply(_ a: BigUInt, _ b: BigUInt) -> BigUInt {
        guard !a.isZero && !b.isZero else { return BigUInt(0) }
        var out = [UInt32](repeating: 0, count: a.limbs.count + b.limbs.count)
        for i in 0..<a.limbs.count {
            var carry: UInt64 = 0
            let ai = UInt64(a.limbs[i])
            for j in 0..<b.limbs.count {
                let prod = ai * UInt64(b.limbs[j]) + UInt64(out[i + j]) + carry
                out[i + j] = UInt32(truncatingIfNeeded: prod)
                carry = prod >> 32
            }
            out[i + b.limbs.count] = UInt32(truncatingIfNeeded: UInt64(out[i + b.limbs.count]) + carry)
        }
        var res = BigUInt()
        res.limbs = out
        res.normalize()
        return res
    }

    static func modulo(_ dividend: BigUInt, _ divisor: BigUInt) -> BigUInt {
        if dividend.compare(divisor) < 0 { return dividend }
        var remainder = BigUInt(0)
        for i in stride(from: dividend.bitWidth - 1, through: 0, by: -1) {
            remainder = remainder.shiftedLeft(by: 1)
            if dividend.bit(at: i) {
                remainder.setBit(at: 0)
            }
            if remainder.compare(divisor) >= 0 {
                remainder = remainder.subtracting(divisor)
            }
        }
        return remainder
    }

    static func modPow(base: BigUInt, exponent: UInt32, modulus: BigUInt) -> BigUInt {
        var result = BigUInt(1)
        var b = modulo(base, modulus)
        var e = exponent
        while e > 0 {
            if e & 1 == 1 {
                result = modulo(multiply(result, b), modulus)
            }
            e >>= 1
            if e > 0 {
                b = modulo(multiply(b, b), modulus)
            }
        }
        return result
    }

    func toHex() -> String {
        guard !isZero else { return "0" }
        var hex = ""
        for i in stride(from: limbs.count - 1, through: 0, by: -1) {
            if i == limbs.count - 1 {
                hex += String(limbs[i], radix: 16)
            } else {
                hex += String(format: "%08x", limbs[i])
            }
        }
        return hex
    }
}
