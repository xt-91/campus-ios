import Foundation

/// 无符号大整数（32 位小端 limb），仅用于复刻 CAS 前端 RSA 密码加密。
struct BigUInt: Comparable {
    var limbs: [UInt32]

    static let zero = BigUInt(limbs: [])

    init(limbs raw: [UInt32]) {
        var v = raw
        while let last = v.last, last == 0 { v.removeLast() }
        self.limbs = v
    }

    init(uint32 v: UInt32) {
        self.limbs = v == 0 ? [] : [v]
    }

    init?(hex: String) {
        let s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        self.limbs = []
        for ch in s {
            guard let d = Int(String(ch), radix: 16) else { return nil }
            self = self * BigUInt(uint32: 16) + BigUInt(uint32: UInt32(d))
        }
    }

    init?(decimal: String) {
        let s = decimal.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        self.limbs = []
        for ch in s {
            guard let d = ch.wholeNumberValue, d >= 0 && d <= 9 else { return nil }
            self = self * BigUInt(uint32: 10) + BigUInt(uint32: UInt32(d))
        }
    }

    var isZero: Bool { limbs.isEmpty }

    var bitCount: Int {
        guard let last = limbs.last else { return 0 }
        return (limbs.count - 1) * 32 + (32 - last.leadingZeroBitCount)
    }

    func bit(_ i: Int) -> UInt32 {
        let idx = i / 32
        guard idx < limbs.count else { return 0 }
        return (limbs[idx] >> UInt32(i % 32)) & 1
    }

    func shiftedLeft(_ bits: Int) -> BigUInt {
        if isZero || bits <= 0 { return self }
        let wordShift = bits / 32
        let bitShift = bits % 32
        var out = [UInt32](repeating: 0, count: limbs.count + wordShift + 1)
        for i in 0..<limbs.count {
            let v = UInt64(limbs[i]) << UInt64(bitShift)
            out[i + wordShift] |= UInt32(v & 0xFFFF_FFFF)
            out[i + wordShift + 1] |= UInt32(v >> 32)
        }
        return BigUInt(limbs: out)
    }

    func shiftedRight(_ bits: Int) -> BigUInt {
        if isZero || bits <= 0 { return self }
        let wordShift = bits / 32
        let bitShift = bits % 32
        if wordShift >= limbs.count { return .zero }
        var out = [UInt32](repeating: 0, count: limbs.count - wordShift)
        for i in 0..<out.count {
            var v = UInt64(limbs[i + wordShift]) >> UInt64(bitShift)
            if bitShift > 0 && (i + wordShift + 1) < limbs.count {
                v |= UInt64(limbs[i + wordShift + 1]) << UInt64(32 - bitShift)
            }
            out[i] = UInt32(v & 0xFFFF_FFFF)
        }
        return BigUInt(limbs: out)
    }

    static func + (a: BigUInt, b: BigUInt) -> BigUInt {
        let n = max(a.limbs.count, b.limbs.count)
        var out = [UInt32](repeating: 0, count: n + 1)
        var carry: UInt64 = 0
        for i in 0..<n {
            let sum = UInt64(a.limbs[safe: i] ?? 0) + UInt64(b.limbs[safe: i] ?? 0) + carry
            out[i] = UInt32(sum & 0xFFFF_FFFF)
            carry = sum >> 32
        }
        out[n] = UInt32(carry)
        return BigUInt(limbs: out)
    }

    static func - (a: BigUInt, b: BigUInt) -> BigUInt {
        let n = max(a.limbs.count, b.limbs.count)
        var out = [UInt32](repeating: 0, count: n)
        var borrow: UInt64 = 0
        for i in 0..<n {
            let av = UInt64(a.limbs[safe: i] ?? 0)
            let bv = UInt64(b.limbs[safe: i] ?? 0) + borrow
            if av >= bv {
                out[i] = UInt32(av - bv)
                borrow = 0
            } else {
                out[i] = UInt32(av + 0x1_0000_0000 - bv)
                borrow = 1
            }
        }
        return BigUInt(limbs: out)
    }

    static func * (a: BigUInt, b: BigUInt) -> BigUInt {
        if a.isZero || b.isZero { return .zero }
        var out = [UInt32](repeating: 0, count: a.limbs.count + b.limbs.count)
        for i in 0..<a.limbs.count {
            var carry: UInt64 = 0
            for j in 0..<b.limbs.count {
                let cur = UInt64(out[i + j]) + UInt64(a.limbs[i]) * UInt64(b.limbs[j]) + carry
                out[i + j] = UInt32(cur & 0xFFFF_FFFF)
                carry = cur >> 32
            }
            var k = i + b.limbs.count
            while carry > 0 {
                let cur = UInt64(out[k]) + carry
                out[k] = UInt32(cur & 0xFFFF_FFFF)
                carry = cur >> 32
                k += 1
            }
        }
        return BigUInt(limbs: out)
    }

    static func < (a: BigUInt, b: BigUInt) -> Bool {
        if a.limbs.count != b.limbs.count { return a.limbs.count < b.limbs.count }
        for i in stride(from: a.limbs.count - 1, through: 0, by: -1) {
            if a.limbs[i] != b.limbs[i] { return a.limbs[i] < b.limbs[i] }
        }
        return false
    }

    static func % (a: BigUInt, b: BigUInt) -> BigUInt {
        guard !b.isZero else { return a }
        if a < b { return a }
        var rem = BigUInt.zero
        for i in stride(from: a.bitCount - 1, through: 0, by: -1) {
            rem = rem.shiftedLeft(1)
            if a.bit(i) == 1 { rem = rem + BigUInt(uint32: 1) }
            if !(rem < b) { rem = rem - b }
        }
        return rem
    }

    func modPow(e: BigUInt, n: BigUInt) -> BigUInt {
        guard !n.isZero else { return .zero }
        var result = BigUInt(uint32: 1)
        var base = self % n
        var exp = e
        while !exp.isZero {
            if exp.bit(0) == 1 { result = (result * base) % n }
            exp = exp.shiftedRight(1)
            if !exp.isZero { base = (base * base) % n }
        }
        return result
    }

    func hexPadded(to length: Int) -> String {
        var s = limbs.reversed().map { String(format: "%08x", $0) }.joined()
        if s.isEmpty { s = "0" }
        s = s.replacingOccurrences(of: "^0+", with: "", options: .regularExpression)
        if s.isEmpty { s = "0" }
        if s.count < length {
            s = String(repeating: "0", count: length - s.count) + s
        }
        return s
    }
}

/// 复刻 CAS 官方前端 W(e,t)：按 16-bit digit 低位到高位打包明文后 RSA 加密，密文补齐 256 位 hex。
enum CasCrypto {
    static func encrypt(password: String, exponent: String, modulus: String) -> String? {
        guard let n = BigUInt(hex: modulus), let e = BigUInt(decimal: exponent) else { return nil }
        let units = Array(password.utf16)
        var m = BigUInt.zero
        for i in 0..<63 {
            let lo = (2 * i < units.count) ? UInt32(units[2 * i]) : 0
            let hi = (2 * i + 1 < units.count) ? UInt32(units[2 * i + 1]) : 0
            let digit = lo + (hi << 8)
            m = m + BigUInt(uint32: digit).shiftedLeft(16 * i)
        }
        return m.modPow(e: e, n: n).hexPadded(to: 256)
    }
}
