//
//  CloudAPI.swift
//  趣智校园云端接口（与 Android 版 Cloud.java 一致）
//  内网调试：把 baseOverride 改成 http://电脑IP:8000 就指向本地假云端（Info.plist 里要允许 http）
//

import Foundation

struct WvSession: Codable {
    var loginCode = ""
    var userId = ""
    var projectId = ""
    var accountId = ""
    var telephone = ""
    var userName = ""
    var balance = ""

    private static let key = "wv.session"

    static func load() -> WvSession? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WvSession.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: WvSession.key)
        }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

struct CloudDevice {
    var found = false
    var deviceId = 0
    var deviceName = ""
    var snCode = ""
    var macAddress = ""
    var projectName = ""
    var online = false

    var displayName: String {
        if !deviceName.isEmpty { return deviceName }
        if !snCode.isEmpty { return "水表 \(snCode)" }
        return macAddress.isEmpty ? "未识别设备" : macAddress
    }
}

enum Cloud {

    static let officialBase = "https://v3-api.china-qzxy.cn"
    static let ua = "okhttp/4.2.2"
    static let version = "6.5.30"
    static let bigTypeId = 4
    static let smallTypeId = 1

    /// 内网调试用；空串 = 官方
    static var baseOverride = ""

    static func apiBase() -> String {
        var b = baseOverride.trimmingCharacters(in: .whitespaces)
        while b.hasSuffix("/") { b.removeLast() }
        return b.isEmpty ? officialBase : b
    }

    // MARK: - 接口

    static func smsSecret(_ phone: String) -> String {
        guard phone.count == 11 else { return "" }
        let head = String(phone.prefix(3))
        let tail = String(phone.suffix(4))
        return Klcxkj.md5(head + tail + "klcx")
    }

    static func sendSms(_ phone: String) async throws {
        let params = [
            ("phoneSystem", "ios"),
            ("platform", "1"),
            ("secret", smsSecret(phone)),
            ("telephone", phone),
            ("typeId", "3"),
            ("version", version)
        ]
        let json = try await request("GET", "/user/verification/code/get", params, nil)
        try check(json, what: "发码失败")
        Log.add("验证码已发出（云端受理）")
    }

    static func login(phone: String, code: String) async throws -> WvSession {
        let params = [
            ("phoneSystem", "ios"),
            ("smsCode", code),
            ("telephone", phone),
            ("type", "5"),
            ("version", version)
        ]
        let json = try await request("POST", "/user/registerAndLogin", params, nil)
        try check(json, what: "登录失败")
        guard let data = json["data"] as? [String: Any] else { throw WVError("登录返回没有 data") }
        let ua = data["userAccount"] as? [String: Any] ?? [:]
        var s = WvSession()
        s.loginCode = str(data["loginCode"])
        s.userId = str(data["userId"])
        s.projectId = str(ua["projectId"])
        s.accountId = str(ua["accountId"])
        s.userName = str(ua["name"])
        s.telephone = str(data["telephone"])
        if s.telephone.isEmpty { s.telephone = phone }
        s.balance = moneyText(ua["accountRealMoney"])
        if s.loginCode.isEmpty || s.userId.isEmpty { throw WVError("登录返回缺少 loginCode / userId") }
        s.save()
        Log.add("登录成功：\(s.userName.isEmpty ? s.telephone : s.userName) · 项目 \(s.projectId) · 余额 \(s.balance) 元")
        return s
    }

    static func deviceInfo(_ s: WvSession, mac: String) async throws -> CloudDevice {
        let params = [
            ("projectId", s.projectId),
            ("isNew", "1"),
            ("macAddress", mac),
            ("loginCode", s.loginCode),
            ("userId", s.userId),
            ("accountId", s.accountId),
            ("telephone", s.telephone)
        ]
        let json = try await request("GET", "/device/info/mac", params, nil)
        guard (json["errorCode"] as? Int ?? -1) == 0 else { return CloudDevice() }
        var node = json["data"]
        if let arr = node as? [Any] { node = arr.first }
        guard let o = node as? [String: Any] else { return CloudDevice() }
        var d = CloudDevice()
        d.found = true
        d.deviceId = o["deviceId"] as? Int ?? Int(str(o["deviceId"])) ?? 0
        d.deviceName = str(o["deviceName"]).isEmpty ? str(o["DevName"]) : str(o["deviceName"])
        d.snCode = str(o["snCode"])
        d.macAddress = str(o["macAddress"])
        d.projectName = str(o["projectName"])
        d.online = (o["isOnline"] as? Bool) ?? false
        if d.deviceName.isEmpty {
            let room = str(o["buildingName"]) + str(o["floorName"]) + str(o["roomName"])
            d.deviceName = room.trimmingCharacters(in: .whitespaces)
        }
        Log.add("云端设备：\(d.displayName) · deviceId=\(d.deviceId) · 表号 \(d.snCode)")
        return d
    }

    /// 下发费率（开阀）。返回 downData / 下单时的 useCount / rate
    static func rateOrder(_ s: WvSession, deviceId: Int, randomNumber: String,
                          protocolType: String, mac: String) async throws
        -> (downData: String, useCount: Int, rate: Int) {

        let raw = "deviceId" + String(deviceId) + "randomNumber" + randomNumber
            + "telephone" + s.telephone + "xfModel" + "0"
        let sig = Klcxkj.signature(raw, loginCode: s.loginCode)
        let params = [
            ("xfModel", "0"),
            ("loginCode", s.loginCode),
            ("protocolType", protocolType),
            ("randomNumber", randomNumber),
            ("projectId", s.projectId),
            ("orderAuthCode", "ble_" + String(Int(Date().timeIntervalSince1970 * 1000))),
            ("deviceId", String(deviceId)),
            ("smallTypeId", String(smallTypeId)),
            ("signature", sig),
            ("telephone", s.telephone),
            ("macAddress", mac),
            ("bigTypeId", String(bigTypeId)),
            ("userId", s.userId),
            ("accountId", s.accountId),
            // 云端自 2026-12 起对下单接口做客户端门禁：缺 phoneSystem 会直接回
            // 「系统版本错误,请更新到最新版本」（与安卓端同因），补上即可通过
            ("phoneSystem", "ios")
        ]
        let json = try await request("POST", "/order/ali/downRate/bluetooth/rateOrder", params, nil)
        try check(json, what: "下单失败")
        let data = json["data"] as? [String: Any] ?? [:]
        let down = str(data["downData"])
        if down.isEmpty { throw WVError("云端没有返回 downData") }
        let useCount = data["useCount"] as? Int ?? -1
        let rate = data["rate"] as? Int ?? 0
        Log.add("下单成功：downData \(down.count / 2)B · rate=\(rate) 厘 · useCount=\(useCount)")
        return (down, useCount, rate)
    }

    /// 上传结算流水（小写），返回云端 clData
    static func upload(_ s: WvSession, xfData: String, randomNumber: String,
                       protocolType: String) async throws -> String? {

        let lower = xfData.lowercased()
        let raw = "loginCode" + s.loginCode + "telephone" + s.telephone + "xfData" + lower
        let sig = Klcxkj.signature(raw, loginCode: s.loginCode)
        let params = [
            ("loginCode", s.loginCode),
            ("protocolType", protocolType),
            ("telephone", s.telephone),
            ("userId", s.userId),
            ("accountId", s.accountId),
            ("xfData", lower),
            ("randomNumber", randomNumber),
            ("signature", sig),
            ("projectId", s.projectId),
            ("phoneSystem", "ios")   // 结算上传同样有这道门禁
        ]
        var attempt = 0
        while true {
            let json = try await request("POST", "/order/upload/bluetooth/data", params, nil)
            let code = json["errorCode"] as? Int ?? -1
            if code == 531 && attempt < 2 {
                attempt += 1
                Log.add("上传被限流 531，\(3 * attempt) 秒后重试")
                try? await Task.sleep(nanoseconds: UInt64(3_000_000_000 * attempt))
                continue
            }
            if code != 0 && code != 206 && code != 7 {
                throw WVError("上传失败 code=\(code) \(str(json["errorMessage"]))")
            }
            let data = json["data"] as? [String: Any] ?? [:]
            if let money = data["consumeMoney"] {
                Log.add("云端实扣：\(moneyText(money)) 元")
            }
            if let cl = data["clData"] as? String, !cl.isEmpty { return cl }
            return nil
        }
    }

    // MARK: - 底层请求

    private static func check(_ json: [String: Any], what: String) throws {
        let code = json["errorCode"] as? Int ?? -1
        if code != 0 {
            throw WVError("\(what) code=\(code) \(str(json["errorMessage"]))")
        }
    }

    private static func request(_ method: String, _ path: String,
                                _ params: [(String, String)],
                                _ extraHeaders: [String: String]?) async throws -> [String: Any] {
        var urlString = apiBase() + path
        var body: Data?

        if method == "GET" {
            let q = params.map { urlEncode($0.0) + "=" + urlEncode($0.1) }.joined(separator: "&")
            if !q.isEmpty { urlString += "?" + q }
        } else {
            body = params.map { urlEncode($0.0) + "=" + urlEncode($0.1) }
                .joined(separator: "&").data(using: .utf8)
        }

        guard let url = URL(string: urlString) else { throw WVError("接口地址不合法：\(urlString)") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            req.httpBody = body
            req.setValue("application/x-www-form-urlencoded; charset=UTF-8",
                         forHTTPHeaderField: "Content-Type")
        }
        if let extraHeaders = extraHeaders {
            for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        }

        let start = Date()
        Log.add("→ \(method) \(urlString)")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        let text = String(data: data, encoding: .utf8) ?? ""
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        Log.add("← HTTP \(code) · \(ms)ms · \(text.count)B")
        if !text.isEmpty { Log.add("  " + String(text.prefix(600))) }
        guard !text.isEmpty else { throw WVError("云端返回空响应 HTTP \(code)") }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw WVError("响应不是 JSON")
        }
        if (obj["errorCode"] as? Int ?? 0) == 8 {
            WvSession.clear()
            Log.add("会话已失效，请重新登录")
        }
        return obj
    }

    private static func urlEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    static func str(_ v: Any?) -> String {
        guard let v else { return "" }
        if v is NSNull { return "" }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return String(describing: v)
    }

    /// 云端金额：整数是「厘」，带小数是「元」
    static func moneyText(_ v: Any?) -> String {
        guard let v else { return "" }
        if v is NSNull { return "" }
        if let n = v as? NSNumber {
            return String(format: "%.3f", n.doubleValue / 1000.0)
        }
        let s = str(v).trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return "" }
        if s.contains(".") { return s }
        if let d = Double(s) { return String(format: "%.3f", d / 1000.0) }
        return s
    }
}