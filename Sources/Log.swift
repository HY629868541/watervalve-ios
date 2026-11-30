//
//  Log.swift / BleMeter.swift
//  实时日志 + CoreBluetooth 通道（FF00 服务，FF01 通知，FF02 写）
//

import Foundation
import Combine

final class Log: ObservableObject {
    static let shared = Log()
    @Published private(set) var lines: [String] = []

    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private init() {}

    static func add(_ s: String) {
        DispatchQueue.main.async {
            let stamp = shared.fmt.string(from: Date())
            shared.lines.append("\(stamp)  \(s)")
            if shared.lines.count > 600 {
                shared.lines.removeFirst(shared.lines.count - 600)
            }
        }
    }

    func clear() { lines.removeAll() }

    var text: String { lines.joined(separator: "\n") }
}