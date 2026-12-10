import SwiftUI

// Повторяющиеся шаблоны и календарь отделены от задач (10.12.2026).
// Форма и расписание остаются прежними: отдельный экран не меняет запуск.
struct RoutinesScreen: View {
    @State private var showCalendar = false

    var body: some View {
        ProjectTasksScreen(projectID: nil, showsRoutines: true)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCalendar = true
                    } label: {
                        Image(systemName: "calendar")
                    }
                    .accessibilityLabel("Календарь рутин")
                    .accessibilityIdentifier("routines.calendar")
                }
            }
            .tfSheet(isPresented: $showCalendar) {
                NavigationStack {
                    UpcomingScreen()
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Закрыть") { showCalendar = false }
                            }
                        }
                }
            }
    }
}
