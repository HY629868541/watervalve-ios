//
//  BleMeter.swift
//  CoreBluetooth 通道：扫描 / 连接 / 订阅 FF01 / 写 FF02（20B 分片、逐片等回执）
//

import Foundation
import Combine
import CoreBluetooth

struct BleItem: Identifiable {
    let id: String          // 广播地址
    let name: String
    var rssi: Int
    var looksLikeMeter: Bool { id.uppercased().hasPrefix("C0:15:83") || name.uppercased().contains("KLCXKJ") }
}

/// 一次请求/应答的等待者
private final class Waiter {
    private var cont: CheckedContinuation<SrFrame, Error>?
    private var done = false
    var timer: DispatchWorkItem?

    init(_ cont: CheckedContinuation<SrFrame, Error>) { self.cont = cont }

    func finish(_ result: Result<SrFrame, Error>) {
        guard !done else { return }
        done = true
        timer?.cancel()
        switch result {
        case .success(let f): cont?.resume(returning: f)
        case .failure(let e): cont?.resume(throwing: e)
        }
        cont = nil
    }
}

final class BleMeter: NSObject, ObservableObject {

    static let shared = BleMeter()

    @Published var poweredOn = false
    @Published var connected = false
    @Published var connecting = false
    @Published var items: [BleItem] = []
    @Published var deviceName = ""
    @Published var ledgerMac = ""

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var rxText = ""
    private var waiters: [String: Waiter] = [:]
    private var writeCont: CheckedContinuation<Void, Never>?
    private var scanTimeout: DispatchWorkItem?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - 扫描 / 连接

    func startScan(_ seconds: Double = 12) {
        guard poweredOn else {
            Log.add("蓝牙不可用，先打开蓝牙")
            return
        }
        items.removeAll()
        Log.add("开始扫描 \(Int(seconds)) 秒")
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        scanTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.stopScan()
        }
        scanTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func stopScan() {
        if central.isScanning { central.stopScan() }
        scanTimeout?.cancel()
        Log.add("扫描结束，共 \(items.count) 个设备")
    }

    func connect(_ item: BleItem) {
        guard let target = knownPeripheral(item.id) else {
            Log.add("设备已消失，重新扫描一次")
            startScan()
            return
        }
        stopScan()
        connecting = true
        lastItem = item
        deviceName = item.name
        UserDefaults.standard.set(item.id, forKey: "wv.peripheral")
        central.connect(target, options: nil)
        Log.add("连接 \(item.name) [\(item.id)]")
    }

    /// 等到 connected=true 或超时
    func waitConnected(timeout: Double = 10) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if connected { return true }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return connected
    }

    /// 等到断开
    func waitDisconnected(timeout: Double = 5) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !connected { return true }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        return !connected
    }

    /// 关阀后重连同一台（协议要求：采集必须在新建的连接里做）
    func reconnect(_ item: BleItem, timeout: Double = 10) async throws {
        if connected { disconnect() }
        _ = await waitDisconnected(timeout: 4)
        guard let target = scanned[item.id] else { throw WVError("重连失败：设备已不在缓存里") }
        connecting = true
        lastItem = item
        central.connect(target, options: nil)
        Log.add("重连 \(item.name) [\(item.id)]")
        if !(await waitConnected(timeout: timeout)) {
            connecting = false
            throw WVError("重连超时，靠近水表再试")
        }
    }

    private var scanned: [String: CBPeripheral] = [:]
    private var lastItem: BleItem?

    /// 上一次连的（关阀后要重连同一台）
    var lastConnected: BleItem? { lastItem }

    private func knownPeripheral(_ address: String) -> CBPeripheral? {
        if let p = scanned[address] { return p }
        // iOS 拿不到 MAC，只有系统分配的 UUID：重启 App 后靠它从系统缓存里把设备取回来
        if let saved = UserDefaults.standard.string(forKey: "wv.peripheral"),
           let uuid = UUID(uuidString: saved),
           let p = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            scanned[address] = p
            return p
        }
        return nil
    }

    func disconnect() {
        if let p = peripheral { central.cancelPeripheralConnection(p) }
    }

    // MARK: - 收发

    func queryStatus() async throws -> Query23 {
        let f = try await request(cmd: "23")
        let q = Klcxkj.parseQuery23(f.dataArea)
        if !q.mac.isEmpty { ledgerMac = Klcxkj.fmtMac(q.mac) }
        Log.add("0x23 → state=\(q.state)(\(q.statusText)) deviceId=\(q.deviceIdInt) "
                + "project=\(q.projectInt) protocolType=\(q.protocolType) "
                + "random=\(q.randomNumber) 载荷=\(q.rawLength)B")
        return q
    }

    func openValve(downData: String) async throws {
        let f = try await request(cmd: "21", data: downData, timeout: 12)
        guard f.dataArea.hasPrefix("80") else { throw WVError("开阀被拒：\(f.dataArea)") }
        Log.add("0x21 开阀成功")
    }

    func closeValve() async throws {
        let f = try await request(cmd: "22")
        guard f.dataArea.hasPrefix("80") else { throw WVError("关阀被拒：\(f.dataArea)") }
        Log.add("0x22 关阀成功")
    }

    /// 采集消费流水：返回（解析结果, 含 80 状态的原始 dataArea）
    func collectFlow() async throws -> (flow: Flow85?, xfData: String) {
        let f = try await request(cmd: "85", timeout: 12)
        guard f.dataArea.hasPrefix("80") else { throw WVError("采集被拒：\(f.dataArea)") }
        let flow = Klcxkj.parseFlow85(f.dataArea)
        Log.add("0x85 采集 \(f.dataArea.count / 2)B：\(flow?.brief ?? "长度不足")")
        return (flow, f.dataArea)
    }

    func writeClearCode(_ code: String) async throws {
        let f = try await request(cmd: "86", data: code, timeout: 12)
        guard f.dataArea.hasPrefix("80") else { throw WVError("清账被拒：\(f.dataArea)") }
        Log.add("0x86 清账成功")
    }

    func request(cmd: String, data: String = "00", timeout: TimeInterval = 8) async throws -> SrFrame {
        guard connected, peripheral != nil, writeChar != nil else { throw WVError("还没连接水表") }
        let key = cmd.uppercased()
        let frame = Klcxkj.buildFrame(cmd: cmd, data: data)
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<SrFrame, Error>) in
            if let stale = self.waiters[key] {
                stale.finish(.failure(WVError("上一个 0x\(cmd) 请求还没结束")))
            }
            let waiter = Waiter(cont)
            self.waiters[key] = waiter
            let work = DispatchWorkItem { waiter.finish(.failure(WVError("等 0x\(cmd) 应答超时"))) }
            waiter.timer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
            Task {
                do { try await self.writeFrame(frame) }
                catch { waiter.finish(.failure(error)) }
            }
        }
    }

    private func writeFrame(_ text: String) async throws {
        guard let p = peripheral, let ch = writeChar else { throw WVError("写通道还没就绪") }
        guard let payload = (text + "\n").data(using: .utf8) else { throw WVError("帧编码失败") }
        Log.add("→ \(text)")
        var offset = 0
        while offset < payload.count {
            let end = min(offset + 20, payload.count)
            let chunk = payload.subdata(in: offset..<end)
            await writeChunk(chunk, on: p, characteristic: ch)
            offset = end
            if offset < payload.count {
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
        }
    }

    private func writeChunk(_ chunk: Data, on p: CBPeripheral, characteristic ch: CBCharacteristic) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writeCont = cont
            p.writeValue(chunk, for: ch, type: .withResponse)
            // 回执丢了也别把整条流程卡死
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.resumeWrite()
            }
        }
    }

    private func resumeWrite() {
        let c = writeCont
        writeCont = nil
        c?.resume()
    }

    /// 特征 UUID 比较：系统对 16 位 UUID 只返回短形式（FF02），这里两种写法都认
    private func uuidIs(_ ch: CBCharacteristic, _ full: String) -> Bool {
        let u = ch.uuid.uuidString.uppercased()
        if u == full.uppercased() { return true }
        let short = String(full.uppercased().dropFirst(4).prefix(4))
        return u == short
    }

    private func handleIncoming(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let frame = Klcxkj.parseFrame(trimmed) else {
            Log.add("← \(trimmed)（不是有效帧）")
            return
        }
        Log.add("← 0x\(frame.fun) \(frame.dataArea)")
        if let waiter = waiters[frame.fun] {
            waiters.removeValue(forKey: frame.fun)
            waiter.finish(.success(frame))
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension BleMeter: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        poweredOn = central.state == .poweredOn
        Log.add("蓝牙状态：\(stateName(central.state))")
        if !poweredOn {
            connected = false
            writeChar = nil
            notifyChar = nil
        }
    }

    private func stateName(_ s: CBManagerState) -> String {
        switch s {
        case .poweredOn: return "已开启"
        case .poweredOff: return "未开启"
        case .unauthorized: return "未授权（设置里允许蓝牙）"
        case .unsupported: return "不支持"
        case .resetting: return "重启中"
        default: return "未知"
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {

        let addr = peripheral.identifier.uuidString
        let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let name = advName.isEmpty ? (peripheral.name ?? "未命名设备") : advName
        scanned[addr] = peripheral
        let rssiValue = RSSI.intValue
        if let idx = items.firstIndex(where: { $0.id == addr }) {
            items[idx].rssi = rssiValue
        } else {
            items.append(BleItem(id: addr, name: name, rssi: rssiValue))
            // 像水表的排前面
            items.sort { a, b in
                if a.looksLikeMeter != b.looksLikeMeter { return a.looksLikeMeter }
                return a.rssi > b.rssi
            }
            Log.add("发现 \(name)  \(rssiValue)dBm")
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Log.add("已连接，发现服务…")
        self.peripheral = peripheral
        peripheral.delegate = self
        peripheral.discoverServices([CBUUID(string: Klcxkj.serviceUUID)])
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        connecting = false
        connected = false
        Log.add("连接失败：\(error?.localizedDescription ?? "未知原因")")
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        connected = false
        connecting = false
        writeChar = nil
        notifyChar = nil
        self.peripheral = nil
        let pending = waiters
        waiters.removeAll()
        for (_, w) in pending { w.finish(.failure(WVError("连接已断开"))) }
        if let error = error {
            Log.add("已断开：\(error.localizedDescription)")
        } else {
            Log.add("已断开")
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BleMeter: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services, !services.isEmpty else {
            Log.add("没找到 FF00 服务：这个设备可能不是水表")
            connecting = false
            return
        }
        for s in services {
            peripheral.discoverCharacteristics(
                [CBUUID(string: Klcxkj.writeUUID), CBUUID(string: Klcxkj.notifyUUID)], for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard let chars = service.characteristics else { return }
        for ch in chars {
            if uuidIs(ch, Klcxkj.writeUUID) {
                writeChar = ch
            } else if uuidIs(ch, Klcxkj.notifyUUID) {
                notifyChar = ch
                peripheral.setNotifyValue(true, for: ch)
            }
        }
        if writeChar != nil && notifyChar != nil {
            connected = true
            connecting = false
            rxText = ""
            Log.add("通道就绪（FF01 通知 / FF02 写）")
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let data = characteristic.value, !data.isEmpty else { return }
        rxText += String(decoding: data, as: UTF8.self)
        while let idx = rxText.firstIndex(of: "\n") {
            let line = String(rxText[rxText.startIndex..<idx])
            rxText = String(rxText[rxText.index(after: idx)...])
            handleIncoming(line)
        }
        if rxText.count > 4096 { rxText = "" }   // 防御：没换行的垃圾数据
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        resumeWrite()
    }
}