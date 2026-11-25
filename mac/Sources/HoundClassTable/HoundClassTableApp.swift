import HoundCore
import SwiftUI

@main
@MainActor
struct HoundClassTableApp: App {
    @StateObject private var model: AppModel
    @StateObject private var bar: BarPanelController

    init() {
        let model = AppModel()
        _model = StateObject(wrappedValue: model)
        _bar = StateObject(wrappedValue: BarPanelController(model: model))
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            TimetableView(model: model)
        }
        .defaultSize(width: 1180, height: 780)

        MenuBarExtra {
            MenuBarContent(model: model, bar: bar)
        } label: {
            Text(model.menuBarTitle)
        }
        .menuBarExtraStyle(.menu)
    }
}
