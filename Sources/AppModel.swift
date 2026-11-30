//
//  AppModel.swift
//  业务编排：登录 → 连接 → 0x23 查询 → 下单 → 0x21 开阀 → 0x22 关阀 → 重连 → 0x85 → 上传 → 0x86
//

import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {

    @Published var phone: String = UserDefaults.standard.string(forKey: "wv.phone") ?? ""
    @Published var code: String = ""
    @Published var session: WvSession?
    @Published var deviceTitle: String = ""
    @Published var balanceText: String = ""
    @Published var statusText: String = "未连接"
    @Published var busy = false
    @Published var tip: String = ""

    let ble = BleMeter.shared

    private var lastQuery: Query23?

    init() {
        session = WvSession.load()
        if let s = session {
            balanceText = s.balance.isEmpty ? "" : "\(s.balance) 元"
        }
    }

    var loggedIn: Bool { session != nil }

    // MARK: - 登录

    func sendCode() async {
        let p = phone.trimmingCharacters(in: .whitespaces)
        guard p.count == 11 else { tip = "手机号要 11 位"; return }
        UserDefaults.standard.set(p, forKey: "wv.phone")
        busy = true
        defer { busy = false }
        do {
            try await Cloud.sendSms(p)
            tip = "验证码已发送，收到后会自动登录"
        } catch {
            tip = error.localizedDescription
            Log.add("发码失败：\(error.localizedDescription)")
        }
    }

    func signIn() async {
        let p = phone.trimmingCharacters(in: .whitespaces)
        let c = code.trimmingCharacters(in: .whitespaces)
        guard p.count == 11, !c.isEmpty else { tip = "填手机号和验证码"; return }
        busy = true
        defer { busy = false }
        do {
            let s = try await Cloud.login(phone: p, code: c)
            session = s
            balanceText = s.balance.isEmpty ? "" : "\(s.balance) 元"
            tip = "登录成功"
            // 登录后顺手按台账 MAC 问一次设备名
            if !ble.ledgerMac.isEmpty {
                await refreshDevice(s, mac: ble.ledgerMac)
            }
        } catch {
            tip = error.localizedDescription
            Log.add("登录失败：\(error.localizedDescription)")
        }
    }

    func signOut() {
        WvSession.clear()
        session = nil
        balanceText = ""
        deviceTitle = ""
        tip = "已退出"
    }

    // MARK: - 设备

    func scan() {
        ble.startScan(12)
    }

    func connect(_ item: BleItem) {
        ble.connect(item)
        statusText = "连接中…"
        Task {
            let ok = await ble.waitConnected(timeout: 10)
            statusText = ok ? "已连接" : "连接失败"
            if ok {
                await queryState()
                if let s = session, !ble.ledgerMac.isEmpty {
                    await refreshDevice(s, mac: ble.ledgerMac)
                }
            }
        }
    }

    private func refreshDevice(_ s: WvSession, mac: String) async {
        do {
            let d = try await Cloud.deviceInfo(s, mac: mac)
            if d.found {
                deviceTitle = d.displayName
                Log.add("设备识别：\(d.displayName)（deviceId \(d.deviceId)）")
            } else {
                deviceTitle = "云端没有这台表（\(mac)）"
            }
        } catch {
            Log.add("查设备失败：\(error.localizedDescription)")
        }
    }

    func queryState() async {
        do {
            let q = try await ble.queryStatus()
            lastQuery = q
            statusText = q.statusText
        } catch {
            Log.add("查询失败：\(error.localizedDescription)")
            statusText = "查询失败"
        }
    }

    // MARK: - 开 / 关

    func openWater() async {
        guard !busy else { return }
        guard let s = session else { tip = "先登录"; return }
        guard ble.connected else { tip = "先连接水表"; return }
        busy = true
        defer { busy = false }
        do {
            var q = try await ble.queryStatus()
            lastQuery = q
            if q.state != "00" {
                Log.add("设备当前 \(q.statusText)，先补结算")
                try await settle(session: s, query: q)
                q = try await ble.queryStatus()
                lastQuery = q
                if q.state != "00" { throw WVError("设备仍未空闲，开阀中止") }
            }
            let mac = ble.ledgerMac.isEmpty ? Klcxkj.fmtMac(q.mac) : ble.ledgerMac
            var devId = q.deviceIdInt
            if devId <= 0 {
                let d = try await Cloud.deviceInfo(s, mac: mac)
                devId = d.deviceId
            }
            guard devId > 0 else { throw WVError("拿不到 deviceId") }
            let order = try await Cloud.rateOrder(s, deviceId: devId, randomNumber: q.randomNumber,
                                                  protocolType: q.protocolType, mac: mac)
            try await ble.openValve(downData: order.downData)
            statusText = "放水中"
            tip = "已开始放水"
        } catch {
            Log.add("开水中止：\(error.localizedDescription)")
            tip = error.localizedDescription
        }
    }

    func closeWater() async {
        guard !busy else { return }
        guard let s = session else { tip = "先登录"; return }
        guard ble.connected else { tip = "先连接水表"; return }
        busy = true
        defer { busy = false }
        let item = ble.lastConnected
        do {
            try await ble.closeValve()
            statusText = "已关阀"

            // 关阀后必须断开重连再采集：同一连接里采集云端会判 226
            if let item = item {
                ble.disconnect()
                _ = await ble.waitDisconnected(timeout: 5)
                try await ble.reconnect(item)
            }
            var q = try await ble.queryStatus()
            lastQuery = q
            if q.state == "00" {
                Log.add("state=0，本次没有待结算流水")
                statusText = "空闲"
                return
            }
            try await settle(session: s, query: q)
            q = try await ble.queryStatus()
            lastQuery = q
            statusText = q.statusText
            tip = "结算完成（\(q.statusText)）"
        } catch {
            Log.add("关水中止：\(error.localizedDescription)")
            tip = error.localizedDescription
        }
    }

    /// 0x85 采集 → 上传 → 拿 clData 解出清账码 → 0x86 写回
    private func settle(session s: WvSession, query q: Query23) async throws {
        let collected = try await ble.collectFlow()
        guard let flow = collected.flow else { throw WVError("流水不足 42B，无法结算") }
        Log.add("流水：\(flow.brief) → \(flow.yuanText)")

        let random = q.randomNumber.isEmpty ? (lastQuery?.randomNumber ?? "") : q.randomNumber
        let proto = q.protocolType.isEmpty ? (lastQuery?.protocolType ?? "") : q.protocolType
        let clData = try await Cloud.upload(s, xfData: collected.xfData,
                                            randomNumber: random, protocolType: proto)
        guard let clData = clData, let clear = Klcxkj.clearCode(from: clData) else {
            Log.add("云端没给清账码，等设备自行结算")
            return
        }
        Log.add("清账码 \(clear.count / 2)B：\(clear)")
        try await ble.writeClearCode(clear)
    }
}