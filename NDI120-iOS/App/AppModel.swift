import Foundation
import Observation
import UIKit

@MainActor @Observable
final class AppModel {
    var configuration = StreamConfiguration()
    var snapshot: StreamSnapshot?
    var error: String?
    var picking = false
    var showTestPattern = false
    @ObservationIgnored private var store: SharedStore?
    @ObservationIgnored private var activeSession: AnyObject?

    var sdkReady: Bool { NDIBridge.sdkAvailable }
    var running: Bool { ["running", "paused"].contains(snapshot?.state ?? "") }
    var stale: Bool { snapshot.map { Date().timeIntervalSince($0.updatedAt) > 5 } ?? false }
    var usesModernCapture: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }
    var displayHz: Int {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first?.screen.maximumFramesPerSecond ?? 60
    }
    var status: String {
        if picking { return "等待系统共享确认" }
        if running && stale { return "等待新画面／统计" }
        return snapshot?.message ?? "准备投屏"
    }

    init() {
        do {
            let store = try SharedStore()
            self.store = store
            configuration = try store.loadConfiguration()
            snapshot = try store.readSnapshot()
        } catch { self.error = error.localizedDescription }
    }

    func refreshConfiguration() {
        guard !running, !picking else { return }
        do { if let store { configuration = try store.loadConfiguration() } }
        catch { self.error = error.localizedDescription }
    }

    func save() {
        do {
            guard let store else { throw StreamError.message("共享配置目录尚未准备好。") }
            try store.saveConfiguration(configuration)
        } catch { self.error = error.localizedDescription }
    }

    func poll() async {
        while !Task.isCancelled {
            do {
                if let store { snapshot = try store.readSnapshot() }
                try await Task.sleep(for: .seconds(1))
            } catch is CancellationError { return }
            catch {
                self.error = error.localizedDescription
                return
            }
        }
    }

    func begin() {
        do {
            configuration = try configuration.validated()
            guard let store else { throw StreamError.message("共享配置目录尚未准备好。") }
            try store.saveConfiguration(configuration)
            guard sdkReady else {
                throw StreamError.message("当前构建为界面预览。请在 Mac 导入官方 iOS NDI SDK，再编译安装到真机。")
            }
            #if canImport(ScreenCaptureKit)
            if #available(iOS 27.0, *) {
                let session = try ScreenCaptureSession(configuration: configuration)
                session.onStarted = { [weak self] in self?.picking = false }
                session.onFailure = { [weak self] text in
                    self?.error = text; self?.picking = false; self?.activeSession = nil
                }
                session.onEnd = { [weak self] in self?.picking = false; self?.activeSession = nil }
                activeSession = session
                picking = true
                session.presentPicker()
            }
            #endif
        } catch { self.error = error.localizedDescription; picking = false }
    }

    func stop() async {
        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *), let session = activeSession as? ScreenCaptureSession {
            await session.stop()
            picking = false
        }
        #endif
    }
}
