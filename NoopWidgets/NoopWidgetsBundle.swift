import SwiftUI
import WidgetKit

@main
struct NoopWidgetsBundle: WidgetBundle {
    var body: some Widget {
        VitalsWidget()
        WorkoutLiveActivity()
    }
}
