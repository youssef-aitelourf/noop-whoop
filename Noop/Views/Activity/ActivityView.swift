import NoopCore
import SwiftUI

/// What the body spent and did on the shared day, and the weight.
struct ActivityView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stepsAuthorized = StepCounter.isAuthorized
    @State private var editing: SessionEditing?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    if appState.liveWorkout.isActive {
                        LiveWorkoutHomeCard()
                    }
                    if appState.showsExamples || appState.hasWhoopData || appState.strapStatus.state.isOnline {
                        LiveHeartRateCard()
                    }
                    DataTile(tile: .calories, size: .large, stepsAuthorized: stepsAuthorized)
                    SessionsCard()
                    Button("Ajouter une séance") {
                        editing = SessionEditing(date: appState.selectedDay.date, session: nil)
                    }
                    .buttonStyle(.noopSecondary)
                    stepsAndStrain
                    DataTile(tile: .weight, size: .large, stepsAuthorized: stepsAuthorized)
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.bottom, NoopTheme.Space.m)
                // Figures roll when the day changes.
                .animation(reduceMotion ? nil : .snappy, value: appState.selectedDay.date)
            }
            .refreshable { await appState.refreshAll() }
            .background(DayMomentBackground(page: .activity))
            // No title: the tab and the color of the page say where it is (#36).
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                SideMenuToolbarItem()
                ToolbarItem(placement: .principal) { ToolbarDaySwitcher() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = SessionEditing(date: appState.selectedDay.date, session: nil)
                    } label: {
                        Image(systemName: "plus")
                            .noopToolbarCircle()
                    }
                    .accessibilityLabel("Nouvelle séance")
                }
            }
            .noopTranslucentTopBar()
            .sessionEditorSheet($editing)
        }
        // Permission is not observable: read it again when coming back from the steps page.
        .onAppear { stepsAuthorized = StepCounter.isAuthorized }
    }

    private var stepsAndStrain: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.m))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.m))
        return layout {
            DataTile(tile: .steps, stepsAuthorized: stepsAuthorized)
                .squareCard()
            if appState.showsExamples || appState.hasWhoopData {
                ScoreTile(metric: .strain).squareCard()
            } else {
                StrapTile(title: "Strain, avec le bracelet").squareCard()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
