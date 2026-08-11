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
        MenuBarExtra {
            QuotaMenuView(viewModel: viewModel)
        } label: {
            if let weekly = viewModel.cachedState?.snapshot?.weekly {
                Text("Codex \(weekly.remainingPercent)%")
                    .monospacedDigit()
            } else {
                Label("Codex", systemImage: "gauge.with.dots.needle.50percent")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
