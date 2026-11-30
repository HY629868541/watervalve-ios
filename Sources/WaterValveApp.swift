//
//  WaterValveApp.swift
//  界面：账号 / 水表 / 操作 + 底部常驻实时日志
//

import SwiftUI
import UIKit

@main
struct WaterValveApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {

    @StateObject private var model = AppModel()
    @ObservedObject private var ble = BleMeter.shared
    @ObservedObject private var log = Log.shared

    private var canLogin: Bool { model.phone.count == 11 && !model.code.isEmpty && !model.busy }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    accountCard
                    deviceCard
                    actionCard
                    if !model.tip.isEmpty {
                        Text(model.tip)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(16)
            }
            logPane
        }
        .background(Color(.systemGroupedBackground))
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    // MARK: - 账号

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("账号").font(.headline)

            TextField("手机号", text: $model.phone)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)

            HStack {
                TextField("验证码", text: $model.code)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)

                Button("获取验证码") {
                    Task { await model.sendCode() }
                }
                .buttonStyle(.bordered)
                .disabled(model.busy || model.phone.count != 11)
            }

            Button {
                Task { await model.signIn() }
            } label: {
                Text(model.loggedIn ? "重新登录" : "登录")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canLogin)

            if model.loggedIn {
                HStack {
                    Text("余额 \(model.balanceText)").font(.subheadline)
                    Spacer()
                    Button("退出") { model.signOut() }
                        .font(.footnote)
                }
                if !model.deviceTitle.isEmpty {
                    Text("设备：\(model.deviceTitle)")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 水表

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("水表").font(.headline)
                Spacer()
                Text(ble.connected ? "已连接" : (ble.connecting ? "连接中…" : "未连接"))
                    .font(.caption)
                    .foregroundColor(ble.connected ? .green : .secondary)
            }

            HStack(spacing: 10) {
                Button("扫描水表") { model.scan() }
                    .buttonStyle(.bordered)
                    .disabled(!ble.poweredOn)

                Button("查询状态") {
                    Task { await model.queryState() }
                }
                .buttonStyle(.bordered)
                .disabled(!ble.connected)
            }

            if !ble.deviceName.isEmpty {
                Text("当前：\(ble.deviceName)")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            if !ble.ledgerMac.isEmpty {
                Text("台账 MAC：\(ble.ledgerMac)")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            ForEach(ble.items) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.subheadline)
                        Text("\(item.rssi) dBm" + (item.looksLikeMeter ? " · 像水表" : ""))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("连接") { model.connect(item) }
                        .font(.footnote)
                        .buttonStyle(.bordered)
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 操作

    private var actionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("操作").font(.headline)
                Spacer()
                Text(model.statusText).font(.caption).foregroundColor(.secondary)
            }

            HStack(spacing: 10) {
                Button {
                    Task { await model.openWater() }
                } label: {
                    Text("开水").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy || !ble.connected || !model.loggedIn)

                Button(role: .destructive) {
                    Task { await model.closeWater() }
                } label: {
                    Text("关水并结算").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy || !ble.connected || !model.loggedIn)
            }

            Text("关水会自动：0x22 关阀 → 断开重连 → 0x85 采集 → 上传云端 → 0x86 清账。"
                 + "协议要求同一连接里采集会被判 226，所以中间必须重连。")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 实时日志

    private var logPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("实时日志")
                    .font(.caption).bold()
                    .foregroundColor(.blue)
                Spacer()
                Button("复制") {
                    UIPasteboard.general.string = log.text
                }
                .font(.caption)
                Button("清空") { log.clear() }
                    .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            ScrollViewReader { proxy in
                ScrollView {
                    Text(log.text.isEmpty ? "（还没有日志）" : log.text)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(Color(white: 0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .id("bottom")
                }
                .frame(height: 190)
                .background(Color(white: 0.08))
                .onChange(of: log.lines.count) { _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
        .background(Color(white: 0.12))
    }
}