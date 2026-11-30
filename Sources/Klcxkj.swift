//
//  Klcxkj.swift
//  KLCXKJ 水表帧协议 + 云端签名 / AES 解密
//  移植自 Android 版 com.yg.watervalve（Protocol.java），逻辑逐条对齐
//

import Foundation
import CommonCrypto

struct WVError: LocalizedError {
    let msg: String
    init(_ m: String) { msg = m }
    var errorDescription: String? { msg }
}

/// 一帧应答
struct SrFrame {
    let raw: String        // 去掉 # 的整串 hex
    let fun: String        // 功能码，如 "23"
    let dataArea: String   // 数据域（含首字节 80/81 状态）
}

/// 0x23 查询状态应答
struct Query23 {
    var returnCode = ""
    var projectId = ""
    var deviceId = ""
    var accountId = ""
    var mac = ""
    var protocolType = ""   // commMode
    var randomNumber = ""   // 旧字段名 tacTimes
    var state = ""          // onCharge
    var devType = ""
    var a1 = ""
    var rawLength = 0

    var deviceIdInt: Int { Int(deviceId, radix: 16) ?? 0 }
    var projectInt: Int { Int(projectId, radix: 16) ?? 0 }

    var statusText: String {
        switch state {
        case "00": return "空闲"
        case "01": return "放水中"
        case "02": return "刷卡"
        case "03": return "结算中"
        case "06": return "遗留未结算"
        default: return state.isEmpty ? "未知" : "未知(\(state))"
        }
    }
}

/// 0x85 消费流水
struct Flow85 {
    var raw = ""
    var status = ""
    var time = ""
    var projectId = ""
    var deviceId = ""
    var accountId = ""
    var accountType = ""
    var useCount = 0
    var prepay = 0
    var rate1 = 0
    var rate2 = 0
    var mac = ""
    var ext = ""

    var brief: String {
        "次数=\(useCount) 预扣=\(prepay)厘 费率=\(rate1)/\(rate2)厘"
    }
    var yuanText: String {
        String(format: "%.2f 元", Double(rate1) / 1000.0)
    }
}

enum Klcxkj {

    // MARK: - 常量

    static let signKey = "sign-kailu-855c74a88b8b494187c99b08b8c9a744"
    static let aesKey = "20210118klcx@002".data(using: .utf8)!
    static let serviceUUID = "0000FF00-0000-1000-8000-00805F9B34FB"
    static let writeUUID   = "0000FF02-0000-1000-8000-00805F9B34FB"
    static let notifyUUID  = "0000FF01-0000-1000-8000-00805F9B34FB"
    static let cccdUUID    = "00002902-0000-1000-8000-00805F9B34FB"

    // MARK: - 小工具

    static func norm(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s.uppercased() where !ch.isWhitespace {
            out.append(ch)
        }
        return out
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined()
    }

    static func data(hex: String) throws -> Data {
        let h = norm(hex)
        guard h.count % 2 == 0 else { throw WVError("hex 长度为奇数：\(h)") }
        var out = Data(capacity: h.count / 2)
        var idx = h.startIndex
        while idx < h.endIndex {
            let next = h.index(idx, offsetBy: 2)
            guard let b = UInt8(h[idx..<next], radix: 16) else {
                throw WVError("hex 解析失败：\(h[idx..<next])")
            }
            out.append(b)
            idx = next
        }
        return out
    }

    /// 按字符下标切片（对应 Java 的 sub(string, a, b)）
    static func sub(_ s: String, _ a: Int, _ b: Int) -> String {
        let chars = Array(s)
        if a < 0 || b > chars.count || a >= b { return "" }
        return String(chars[a..<b])
    }

    static func intHex(_ s: String) -> Int {
        Int(s, radix: 16) ?? 0
    }

    static func sumBytes(_ hexStr: String) -> UInt8 {
        let h = norm(hexStr)
        var sum = 0
        var i = 0
        while i + 1 < h.count {
            let a = h.index(h.startIndex, offsetBy: i)
            let b = h.index(a, offsetBy: 2)
            if let v = UInt8(h[a..<b], radix: 16) { sum = (sum + Int(v)) & 0xFF }
            i += 2
        }
        return UInt8(sum)
    }

    // MARK: - 帧

    /// #60 LEN(2B) 80 FUN 00 DATA CS 16
    static func buildFrame(cmd: String, data: String = "00") -> String {
        var c = norm(cmd)
        if c.count < 2 { c = "00" }
        c = String(c.suffix(2))
        var d = norm(data)
        if d.isEmpty { d = "00" }
        let payload = "80" + c + "00" + d
        let len = payload.count / 2
        let cs = sumBytes(payload)
        return "#60" + String(format: "%04X", len) + payload + String(format: "%02X", cs) + "16"
    }

    static func parseFrame(_ raw: String) -> SrFrame? {
        var f = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard f.hasPrefix("#") else { return nil }
        f.removeFirst()
        f = norm(f)
        guard f.count >= 10, f.hasSuffix("16") else { return nil }
        guard let len = Int(sub(f, 2, 6), radix: 16) else { return nil }
        let payloadChars = len * 2
        guard f.count >= 6 + payloadChars + 2 else { return nil }
        let payload = sub(f, 6, 6 + payloadChars)
        let fun = sub(payload, 2, 4)
        let dataArea = sub(payload, 6, payload.count)
        return SrFrame(raw: f, fun: fun, dataArea: dataArea)
    }

    // MARK: - 0x23 解析（两种载荷布局）

    /// 28B：state=p[19] randomNumber=p[21..22] devType=p[23] a1=p[24]，无 protocolType
    /// ≥31B：projectId=p[3..4] MAC=p[13..18] protocolType=p[19]
    ///        randomNumber=p[24..27] state=p[28] devType=p[29] a1=p[30]
    static func parseQuery23(_ da: String) -> Query23 {
        let d = norm(da)
        var q = Query23()
        q.rawLength = d.count / 2
        q.returnCode = sub(d, 0, 2)
        q.deviceId = sub(d, 10, 18)
        q.accountId = sub(d, 18, 26)
        q.mac = sub(d, 26, 38)

        if q.rawLength >= 31 {
            q.projectId = sub(d, 6, 10)
            q.protocolType = sub(d, 38, 40)
            q.randomNumber = sub(d, 48, 56)
            q.state = sub(d, 56, 58)
            q.devType = sub(d, 58, 60)
            q.a1 = sub(d, 60, 62)
        } else if q.rawLength >= 28 {
            q.projectId = sub(d, 6, 10)
            q.protocolType = ""
            q.state = sub(d, 38, 40)
            q.randomNumber = sub(d, 42, 46)
            q.devType = sub(d, 46, 48)
            q.a1 = sub(d, 48, 50)
        } else {
            q.projectId = sub(d, 2, 10)
            q.protocolType = sub(d, 38, 40)
            q.randomNumber = sub(d, 48, 56)
            q.state = sub(d, 56, 58)
            q.devType = sub(d, 58, 60)
            q.a1 = sub(d, 60, 62)
        }
        return q
    }

    // MARK: - 0x85 解析（42B 基础段 + 扩展段）

    static func parseFlow85(_ da: String) -> Flow85? {
        let f = norm(da)
        guard f.count >= 42 * 2 else { return nil }
        var o = Flow85()
        o.raw = f
        o.status = sub(f, 0, 2)
        o.time = sub(f, 2, 14)
        o.projectId = sub(f, 14, 22)
        o.deviceId = sub(f, 22, 30)
        o.accountId = sub(f, 30, 38)
        o.accountType = sub(f, 38, 40)
        o.useCount = intHex(sub(f, 40, 48))
        o.prepay = intHex(sub(f, 48, 56))
        o.rate1 = intHex(sub(f, 56, 64))
        o.rate2 = intHex(sub(f, 64, 72))
        o.mac = sub(f, 72, 84)
        o.ext = sub(f, 84, f.count)
        return o
    }

    static func fmtMac(_ hexMac: String) -> String {
        let h = norm(hexMac)
        guard h.count == 12 else { return hexMac }
        var parts: [String] = []
        var i = 0
        while i < 12 {
            let a = h.index(h.startIndex, offsetBy: i)
            let b = h.index(a, offsetBy: 2)
            parts.append(String(h[a..<b]))
            i += 2
        }
        return parts.joined(separator: ":")
    }

    /// 广播地址 → 台账 MAC：首字节 & 0x3F（C0:15:83:.. → 00:15:83:..）
    static func ledgerMac(from broadcast: String) -> String {
        let parts = broadcast.uppercased().split(separator: ":")
        guard parts.count == 6, let b0 = UInt8(parts[0], radix: 16) else { return broadcast }
        var out = parts.map(String.init)
        out[0] = String(format: "%02X", b0 & 0x3F)
        return out.joined(separator: ":")
    }

    // MARK: - 加密

    static func md5(_ s: String) -> String {
        let data = Data(s.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        data.withUnsafeBytes { buf in
            _ = CC_MD5(buf.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// md5(md5(raw + "&key=" + loginCode) + "&key=" + SIGN_KEY)
    static func signature(_ raw: String, loginCode: String) -> String {
        let inner = md5(raw + "&key=" + loginCode)
        return md5(inner + "&key=" + signKey)
    }

    static func aesEcbDecrypt(_ cipher: Data, key: Data) -> Data? {
        let outLen = cipher.count + kCCBlockSizeAES128
        var out = [UInt8](repeating: 0, count: outLen)
        var moved = 0
        let status = key.withUnsafeBytes { kb -> CCCryptorStatus in
            cipher.withUnsafeBytes { cb -> CCCryptorStatus in
                CCCrypt(CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        kb.baseAddress, key.count, nil,
                        cb.baseAddress, cipher.count,
                        &out, outLen, &moved)
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(out.prefix(moved))
    }

    /// clData（Base64）→ AES/ECB/PKCS5 → "1790000000000-清账码" → 取 - 之后
    static func clearCode(from clData: String) -> String? {
        guard let raw = Data(base64Encoded: clData, options: .ignoreUnknownCharacters)
                ?? (try? data(hex: clData)) else { return nil }
        guard let plain = aesEcbDecrypt(raw, key: aesKey),
              let text = String(data: plain, encoding: .utf8) else { return nil }
        if let dash = text.firstIndex(of: "-") {
            return String(text[text.index(after: dash)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}