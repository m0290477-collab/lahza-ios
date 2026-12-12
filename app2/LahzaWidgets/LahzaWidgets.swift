import AppIntents
import SwiftUI
import WidgetKit

@main
struct LahzaWidgets: WidgetBundle {
    var body: some Widget {
        LahzaCaptureControl()
    }
}

/// Control for the Lock Screen, Control Center and the Action button: opens Lahza ready to shoot.
struct LahzaCaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.irqus.lahza.capture-control") {
            ControlWidgetButton(action: LahzaCaptureIntent()) {
                Label("Lahza", systemImage: "camera.aperture")
            }
        }
        .displayName("Lahza Camera")
        .description("Open Lahza from the Lock Screen or Control Center.")
    }
}
