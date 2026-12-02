import SwiftUI
import ReplayKit

struct ContentView: View {
    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    private let accent = Color(red: 0.36, green: 0.92, blue: 0.78)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero
                    if !model.sdkReady {
                        Label("界面预览构建 · 真机发送需接入 NDI SDK", systemImage: "hammer")
                            .font(.callout).foregroundStyle(.orange)
                    }
                    configurationPanel
                    captureControl
                    metricsPanel
                    instructions
                }
                .padding(22)
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.07))
            .navigationTitle("NDI120")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.showTestPattern = true } label: {
                        Label("动态测试图", systemImage: "waveform.path")
                    }
                }
            }
            .fullScreenCover(isPresented: $model.showTestPattern) { TestPatternScreen() }
            .alert("投屏状态", isPresented: Binding(
                get: { model.error != nil },
                set: { if !$0 { model.error = nil } })) {
                    Button("知道了", role: .cancel) { model.error = nil }
                } message: { Text(model.error ?? "") }
            .task { await model.poll() }
            .onReceive(NotificationCenter.default.publisher(for: .ndiConfigurationUpdated)) { _ in model.refreshConfiguration() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { model.refreshConfiguration() } }
            .onChange(of: model.configuration) { _, _ in model.save() }
        }
        .tint(accent)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("屏幕，流动起来。")
                .font(.title2.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(model.configuration.targetFPS)")
                    .font(.system(size: 86, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                Text("fps 目标").font(.title3).foregroundStyle(accent)
                Spacer()
                Image(systemName: "rectangle.on.rectangle")
                    .font(.system(size: 30)).foregroundStyle(accent)
            }
            Text("NDI 局域网投屏 · \(model.displayHz) Hz 显示设备")
                .font(.subheadline).foregroundStyle(.secondary)
            Text(model.status).font(.subheadline.weight(.semibold)).foregroundStyle(accent)
        }
    }

    private var configurationPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("发送设置").font(.headline)
            TextField("NDI 源名称", text: $model.configuration.sourceName)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("sourceName")
            VStack(alignment: .leading, spacing: 8) {
                Text("目标帧率").font(.subheadline).foregroundStyle(.secondary)
                Picker("目标帧率", selection: $model.configuration.targetFPS) {
                    Text("30").tag(30); Text("60").tag(60); Text("120").tag(120)
                }.pickerStyle(.segmented)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("分辨率上限 · 保持屏幕比例").font(.subheadline).foregroundStyle(.secondary)
                Picker("分辨率上限", selection: $model.configuration.longEdge) {
                    Text("长边 1280").tag(1280); Text("长边 1920").tag(1920)
                }.pickerStyle(.segmented)
            }
            Toggle("发送设备播放的声音", isOn: $model.configuration.sendAppAudio)
            Text("更改设置后重新开始共享。声音不包含麦克风。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .disabled(model.running || model.picking)
        .panel()
    }

    @ViewBuilder private var captureControl: some View {
        if model.usesModernCapture {
            Button {
                if model.running || model.picking { Task { await model.stop() } }
                else { model.begin() }
            } label: {
                Label(model.running || model.picking ? "结束共享" : "选择屏幕并开始投屏",
                      systemImage: model.running || model.picking ? "stop.fill" : "dot.radiowaves.left.and.right")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
            .accessibilityIdentifier("broadcastControl")
        } else {
            HStack(spacing: 18) {
                LegacyBroadcastPicker().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text("点击左侧录屏按钮").font(.headline)
                    Text("在系统面板选择 NDI120 Broadcast，再点开始直播。停止时打开系统录屏面板。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.panel()
        }
    }

    private var metricsPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("实时发送状态").font(.headline)
                Spacer()
                Text(model.snapshot?.backend ?? (model.usesModernCapture ? "ScreenCaptureKit" : "ReplayKit"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            let s = model.snapshot
            HStack(spacing: 12) {
                MetricTile(title: "采集回调", value: formatted(s?.captureFPS), unit: "fps")
                MetricTile(title: "NDI 提交", value: formatted(s?.submittedFPS), unit: "fps")
                MetricTile(title: "接收连接", value: String(s?.receivers ?? 0), unit: "个")
            }
            if let s {
                LabeledContent("画面", value: s.width > 0 ? "\(s.width) × \(s.height)" : "等待采集")
                LabeledContent("NDI 调用耗时 · 平均／峰值",
                               value: String(format: "%.1f / %.1f ms", s.meanSendMS, s.peakSendMS))
                LabeledContent("主动跳过帧数", value: String(s.skippedFrames))
                LabeledContent("音频提交异常", value: String(s.audioFailures))
                if s.thermalState >= 2 {
                    Text("设备温度偏高，系统可能降低采集速度。")
                        .font(.caption).foregroundStyle(.orange)
                }
                if s.targetFPS == 120 && s.state == "running" && s.captureFPS > 0 && s.captureFPS < 110 {
                    Text("当前采集速度低于 120。目标设置不会补出缺少的画面。")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Text("这些数字来自发送端；电脑实际收到多少帧，请使用随附的接收检测工具核对。")
                .font(.caption).foregroundStyle(.secondary)
        }.font(.subheadline).panel()
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("连接方式").font(.headline)
            Text("让手机与电脑处于同一局域网，允许本地网络访问；在电脑的 NDI 接收器中选择上面填写的源名称。")
            Text("120 帧需要动态内容、采集系统、设备和网络共同支持。先打开右上角动态测试图，并关闭低电量模式做实测。")
            Text("默认 1280 长边适合先验证帧率；优先使用有线网卡测试。")
        }.font(.footnote).foregroundStyle(.secondary)
    }

    private func formatted(_ value: Double?) -> String {
        guard let value, !model.stale else { return "—" }
        return String(format: "%.1f", value)
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    func panel() -> some View {
        padding(18).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct LegacyBroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        view.preferredExtension = Bundle.main.bundleIdentifier.map { $0 + ".Broadcast" }
        view.showsMicrophoneButton = false
        view.accessibilityLabel = "开始或停止 NDI 系统投屏"
        return view
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
