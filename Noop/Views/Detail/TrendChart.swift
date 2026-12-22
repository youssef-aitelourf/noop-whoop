import NoopCore
import SwiftUI

struct TrendChart: View {
    let points: [TrendPoint]
    let color: Color
    let label: String
    let format: (Double) -> String

    var body: some View {
        Text(verbatim: "TrendChart")
    }
}

struct PeriodPicker: View {
    @Binding var days: Int

    var body: some View {
        Text(verbatim: "PeriodPicker")
    }
}
