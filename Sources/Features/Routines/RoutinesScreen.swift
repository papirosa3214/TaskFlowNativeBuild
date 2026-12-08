import SwiftUI

// «Задачи по расписанию» (владелец 07.12.2026): обычный список задач, в
// котором остаются только карточки с расписанием. Отдельного экрана
// крон-задач и отдельной формы рутины больше нет — расписание живёт полями
// карточки задачи (`routineRuleKind` и соседние поля модели), а список —
// тот же, что в «Задачах»: строки, свайпы, открытие карточки.
//
// Владелец 08.12.2026: «наверху в правом верхнем углу календарик, неделя и
// месяц». Календарь рутин уже есть (Features/Planner/PlannerScreen.swift,
// `UpcomingScreen`: режимы «Неделя» и «Месяц», данные —
// `GET /schedules/occurrences`). Возвращаем кнопку в шапку списка.
struct RoutinesScreen: View {
    @State private var showCalendar = false

    var body: some View {
        ProjectTasksScreen(projectID: nil, showsOnlyRoutineTasks: true)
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
