//
//  WaterValveApp.swift
//  界面：账号 / 水表 / 操作 + 底部常驻实时日志
//
//  iOS 风格「动态玻璃」界面：
//  · 背景是缓慢漂移的彩色光团（极光），卡片压在上面透出模糊的色彩
//  · iOS 26+（Xcode 26 编译）自动使用系统 Liquid Glass（glassEffect）
//  · 更低版本回退成 Material 毛玻璃 + 高光描边，外观接近
//  只动界面：AppModel / BleMeter / CloudAPI / Klcxkj / Log 一行没改，
//  所有按钮的动作和禁用条件与旧版完全一致。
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

// MARK: - 玻璃基础件

extension View {
    /// 把任意视图变成一块玻璃：iOS 26 用系统 Liquid Glass，其余用 Material + 高光边
    @ViewBuilder
    func glassSurface(cornerRadius: CGFloat = 26) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self.materialGlass(cornerRadius: cornerRadius)
        }
        #else
        self.materialGlass(cornerRadius: cornerRadius)
        #endif
    }

    func materialGlass(cornerRadius: CGFloat) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.08), Color.white.opacity(0.22)],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(0.10), radius: 18, x: 0, y: 8)
    }

    /// 卡片：内边距 + 玻璃
    func glassCard() -> some View {
        self
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: 26)
    }

    /// 输入框：凹进去的浅玻璃
    func glassField() -> some View {
        self
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
            )
    }
}

// MARK: - 按钮样式

/// 次要按钮：玻璃胶囊，按下轻微缩放
struct GlassButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, tint: tint, compact: compact)
    }

    private struct GlassButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        let compact: Bool
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 13 : 15, weight: .semibold))
                .foregroundColor(tint)
                .padding(.horizontal, compact ? 14 : 18)
                .frame(height: compact ? 34 : 46)
                .frame(maxWidth: compact ? nil : .infinity)
                .background(Capsule().fill(.ultraThinMaterial))
                .background(Capsule().fill(tint.opacity(configuration.isPressed ? 0.22 : 0.12)))
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.05)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.8)
                )
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .opacity(enabled ? 1 : 0.4)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
        }
    }
}

/// 主按钮：带光泽的彩色玻璃胶囊
struct ProminentGlassButtonStyle: ButtonStyle {
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        ProminentBody(configuration: configuration, tint: tint)
    }

    private struct ProminentBody: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    Capsule().fill(
                        LinearGradient(
                            colors: [tint.opacity(0.98), tint.opacity(0.78)],
                            startPoint: .top, endPoint: .bottom))
                )
                .overlay(
                    // 顶部光泽
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.38), Color.white.opacity(0.0)],
                                startPoint: .top, endPoint: .center))
                        .padding(1.5)
                        .allowsHitTesting(false)
                )
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
                )
                .shadow(color: tint.opacity(enabled ? 0.38 : 0.0), radius: 14, x: 0, y: 8)
                .scaleEffect(configuration.isPressed ? 0.965 : 1)
                .brightness(configuration.isPressed ? -0.05 : 0)
                .opacity(enabled ? 1 : 0.4)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
        }
    }
}

/// 日志栏上的小胶囊文字按钮
struct MiniPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Color.white.opacity(0.85))
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.28 : 0.14)))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - 动态背景

/// 缓慢漂移的彩色光团，给玻璃提供可透出的色彩
struct AuroraBackground: View {
    @Environment(\.colorScheme) private var scheme
    @State private var drift = false

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            Color(.systemGroupedBackground)

            blob(Color.blue, size: 340, dark: dark)
                .offset(x: drift ? -80 : 90, y: drift ? -260 : -170)
            blob(Color.cyan, size: 300, dark: dark)
                .offset(x: drift ? 120 : -60, y: drift ? -40 : 60)
            blob(Color.indigo, size: 320, dark: dark)
                .offset(x: drift ? -110 : 70, y: drift ? 260 : 170)
            blob(Color.teal, size: 240, dark: dark)
                .offset(x: drift ? 100 : -90, y: drift ? 130 : 260)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 11).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }

    private func blob(_ color: Color, size: CGFloat, dark: Bool) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .blur(radius: 70)
            .opacity(dark ? 0.50 : 0.34)
    }
}

// MARK: - 主界面

struct ContentView: View {

    @StateObject private var model = AppModel()
    @ObservedObject private var ble = BleMeter.shared
    @ObservedObject private var log = Log.shared

    @State private var logOpen = true
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var pulse = false

    private var canLogin: Bool { model.phone.count == 11 && !model.code.isEmpty && !model.busy }

    var body: some View {
        ZStack {
            AuroraBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    heroCard
                    accountCard
                    deviceCard
                    actionCard
                    if !model.tip.isEmpty {
                        Text(model.tip)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            // 日志栏悬浮在内容之上，内容可以从玻璃下面滚过去
            .safeAreaInset(edge: .bottom, spacing: 0) {
                logPane
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(.easeInOut(duration: 0.25), value: model.loggedIn)
        .animation(.easeInOut(duration: 0.25), value: ble.connected)
        .animation(.easeInOut(duration: 0.25), value: model.tip)
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "drop.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(
                    Circle().fill(
                        LinearGradient(colors: [Color.cyan, Color.blue],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.8))
                .shadow(color: Color.blue.opacity(0.35), radius: 8, x: 0, y: 4)

            Text("蓝牙水库")
                .font(.system(size: 20, weight: .bold, design: .rounded))

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(statusLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary.opacity(0.8))
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .glassSurface(cornerRadius: 15)
        }
        .padding(.horizontal, 4)
    }

    private var statusLabel: String {
        ble.connected ? "已连接" : (ble.connecting ? "连接中" : "离线")
    }

    private var statusColor: Color {
        ble.connected ? .green : (ble.connecting ? .orange : Color.gray)
    }

    // MARK: - 状态大卡

    private var heroCard: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(statusColor.opacity(0.35), lineWidth: 2)
                    .frame(width: 64, height: 64)
                    .scaleEffect(pulse && (ble.connected || model.busy) ? 1.35 : 1)
                    .opacity(pulse && (ble.connected || model.busy) ? 0 : 0.9)
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 64, height: 64)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.8))
                Image(systemName: ble.connected ? "drop.fill" : "drop")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundColor(ble.connected ? .blue : .secondary)
            }
            .onAppear {
                withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                    pulse = true
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(ble.connected ? "已连接水表" : "未连接水表")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text(model.statusText)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)

            if model.busy {
                ProgressView()
            }
        }
        .glassCard()
    }

    // MARK: - 账号

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("账号", trailing: model.loggedIn ? "已登录" : nil, trailingColor: .green)

            TextField("手机号", text: $model.phone)
                .keyboardType(.numberPad)
                .glassField()

            HStack(spacing: 10) {
                TextField("验证码", text: $model.code)
                    .keyboardType(.numberPad)
                    .glassField()

                Button("获取验证码") {
                    Task { await model.sendCode() }
                }
                .buttonStyle(GlassButtonStyle(compact: true))
                .frame(height: 46)
                .disabled(model.busy || model.phone.count != 11)
            }

            Button {
                Task { await model.signIn() }
            } label: {
                Text(model.loggedIn ? "重新登录" : "登录")
            }
            .buttonStyle(ProminentGlassButtonStyle())
            .disabled(!canLogin)

            if model.loggedIn {
                HStack {
                    Text("余额 \(model.balanceText)")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Spacer()
                    Button("退出") { model.signOut() }
                        .buttonStyle(GlassButtonStyle(tint: .red, compact: true))
                }
                if !model.deviceTitle.isEmpty {
                    Text("设备：\(model.deviceTitle)")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
        .glassCard()
    }

    // MARK: - 水表

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(
                "水表",
                trailing: ble.connected ? "已连接" : (ble.connecting ? "连接中…" : "未连接"),
                trailingColor: ble.connected ? .green : .secondary)

            HStack(spacing: 10) {
                Button("扫描水表") { model.scan() }
                    .buttonStyle(GlassButtonStyle())
                    .disabled(!ble.poweredOn)

                Button("查询状态") {
                    Task { await model.queryState() }
                }
                .buttonStyle(GlassButtonStyle())
                .disabled(!ble.connected)
            }

            if !ble.deviceName.isEmpty {
                infoRow("当前", ble.deviceName)
            }
            if !ble.ledgerMac.isEmpty {
                infoRow("台账 MAC", ble.ledgerMac)
            }

            ForEach(ble.items) { item in
                HStack(spacing: 12) {
                    Image(systemName: item.looksLikeMeter
                          ? "antenna.radiowaves.left.and.right"
                          : "dot.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(item.looksLikeMeter ? .blue : .secondary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.primary.opacity(0.07)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.system(size: 15, weight: .medium))
                        Text("\(item.rssi) dBm" + (item.looksLikeMeter ? " · 像水表" : ""))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("连接") { model.connect(item) }
                        .buttonStyle(GlassButtonStyle(compact: true))
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .glassCard()
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: ble.items.count)
    }

    // MARK: - 操作

    private var actionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("操作", trailing: model.statusText, trailingColor: .secondary)

            HStack(spacing: 10) {
                Button {
                    Task { await model.openWater() }
                } label: {
                    Label("开水", systemImage: "drop.fill")
                }
                .buttonStyle(ProminentGlassButtonStyle(tint: .blue))
                .disabled(model.busy || !ble.connected || !model.loggedIn)

                Button(role: .destructive) {
                    Task { await model.closeWater() }
                } label: {
                    Label("关水并结算", systemImage: "stop.fill")
                }
                .buttonStyle(ProminentGlassButtonStyle(tint: .red))
                .disabled(model.busy || !ble.connected || !model.loggedIn)
            }

            Text("关水会自动：0x22 关阀 → 断开重连 → 0x85 采集 → 上传云端 → 0x86 清账。"
                 + "协议要求同一连接里采集会被判 226，所以中间必须重连。")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .glassCard()
    }

    // MARK: - 小部件

    private func sectionTitle(_ title: String, trailing: String?, trailingColor: Color) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
            Spacer()
            if let trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(trailingColor)
                    .lineLimit(1)
            }
        }
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key)
                .font(.footnote)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.primary.opacity(0.8))
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    // MARK: - 实时日志

    private func lineColor(_ s: String) -> Color {
        if s.contains("失败") || s.contains("错误") || s.contains("异常") || s.contains("226") {
            return Color(red: 1.0, green: 0.55, blue: 0.55)
        }
        if s.contains("✓") || s.contains("成功") || s.contains("已连接") {
            return Color(red: 0.55, green: 0.92, blue: 0.70)
        }
        return Color.white.opacity(0.82)
    }

    /// 把当前日志写成 txt 再调系统分享（微信/QQ/文件都能收），方便导出来看
    private func exportLog() {
        let text = log.lines.isEmpty ? "（没有日志）" : log.text
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        let name = "watervalve-log-" + fmt.string(from: Date()) + ".txt"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            shareURL = url
            showShare = true
            Log.add("日志已导出：\(name)（\(log.lines.count) 行）")
        } catch {
            Log.add("导出日志失败：\(error.localizedDescription)")
        }
    }

    private var logPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                    .shadow(color: Color.green.opacity(0.8), radius: 4)
                Text("实时日志")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Button("分享") { exportLog() }
                    .buttonStyle(MiniPillStyle())
                Button("复制") {
                    UIPasteboard.general.string = log.text
                }
                .buttonStyle(MiniPillStyle())
                Button("清空") { log.clear() }
                    .buttonStyle(MiniPillStyle())
                Button(logOpen ? "收起" : "展开") {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        logOpen.toggle()
                    }
                }
                .buttonStyle(MiniPillStyle())
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, logOpen ? 8 : 12)

            if logOpen {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            if log.lines.isEmpty {
                                Text("（还没有日志）")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Color.white.opacity(0.5))
                            } else {
                                ForEach(Array(log.lines.enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(lineColor(line))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(12)
                    }
                    .frame(height: 170)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.black.opacity(0.42))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .onChange(of: log.lines.count) { _ in
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showShare) {
            if let url = shareURL {
                ShareSheet(items: [url])
            }
        }
        .background(
            // 深色玻璃底，让白色日志字在任何背景色上都清晰
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.35)
            }
            .environment(\.colorScheme, .dark)
            .clipShape(TopRoundedShape(radius: 26))
            .overlay(
                TopRoundedShape(radius: 26)
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.8)
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }
}

/// 系统分享面板（iOS 15 没有 ShareLink）
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 只有上方两角是圆角
struct TopRoundedShape: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: radius, height: radius))
        return Path(path.cgPath)
    }
}
