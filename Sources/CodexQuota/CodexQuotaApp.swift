import SwiftUI

@main
@MainActor
struct CodexQuotaApp: App {
    @StateObject private var viewModel: QuotaMenuViewModel
    private let lifecycle: QuotaAppLifecycle

    init() {
        let model = QuotaMenuViewModel()
        _viewModel = StateObject(wrappedValue: model)
        let lifecycle = QuotaAppLifecycle(refresher: model)
        self.lifecycle = lifecycle
        lifecycle.start()
    }

    var body: some Scene {
        MenuBarExtra("Codex Quota", systemImage: "gauge.with.dots.needle.50percent") {
            QuotaMenuView(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)
    }
}
