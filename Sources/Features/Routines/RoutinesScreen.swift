import SwiftUI

/// В этом разделе только рутины Гермеса. Карточки TaskFlow — в «Задачах».
struct RoutinesScreen: View {
    @State private var store = HermesRoutinesStore()
    @State private var selected: ApiHermesRoutine?
    @State private var showCalendar = false

    var body: some View {
        List {
            if store.routines.isEmpty {
                if let error = store.errorMessage {
                    TFErrorBanner(error, variant: .inline)
                } else if store.isLoading {
                    TFLoading(.block)
                } else {
                    TFEmptyState(icon: "clock", text: "У Гермеса пока нет рутин")
                }
            }
            HermesRoutinesSection(store: store, selection: $selected)
        }
        .listStyle(.plain)
        .tfScreenBackground()
        .tfNativeHeader("Рутины", displayMode: .inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showCalendar = true } label: {
                    Image(systemName: "calendar")
                }
                .accessibilityLabel("Календарь рутин Гермеса")
                .accessibilityIdentifier("routines.calendar")
            }
        }
        .task { await store.load() }
        .tfSheet(item: $selected) { routine in
            HermesRoutineSheet(routine: routine, store: store)
        }
        .tfSheet(isPresented: $showCalendar) {
            NavigationStack {
                UpcomingScreen(hermesOnly: true)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Закрыть") { showCalendar = false }
                        }
                    }
            }
        }
    }
}
