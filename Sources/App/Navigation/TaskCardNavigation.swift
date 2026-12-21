import SwiftUI

/// Карточки старого формата больше не открываются из списков.
struct TaskCardLink<Label: View>: View {
    let taskID: String
    @ViewBuilder let label: () -> Label

    var body: some View { label() }
}

extension View {
    /// В «Состоянии системы» остаются переходы на остальные экраны.
    // Старый маршрут карточки задачи поглощаем, не открывая пустой экран.
    func taskCardNavigation(route: Binding<AppRoute?>) -> some View {
        navigationDestination(item: Binding<AppRoute?>(
            get: {
                if case .taskDetail = route.wrappedValue {
                    return nil
                }
                return route.wrappedValue
            },
            set: { value in
                if case .taskDetail = route.wrappedValue { return }
                route.wrappedValue = value
            }
        )) { routeDestination($0) }
    }
}
