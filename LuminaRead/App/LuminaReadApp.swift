import SwiftData
import SwiftUI

@main
struct LuminaReadApp: App {
    @State private var model: AppModel?

    @MainActor
    init() {
        _model = State(initialValue: AppModel.make())
    }

    var body: some Scene {
        WindowGroup {
            if let model {
                RootView()
                    .environment(model)
                    .environment(\.locale, Locale(identifier: "uk_UA"))
                    .modelContainer(model.container)
            } else {
                ContentUnavailableView(
                    "Не вдалося відкрити базу даних",
                    systemImage: "externaldrive.badge.xmark",
                    description: Text("Звільніть місце на iPhone і запустіть застосунок ще раз.")
                )
            }
        }
    }
}
