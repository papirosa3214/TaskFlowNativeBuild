import XCTest
import SnapshotTesting
import SwiftUI
@testable import TaskFlow

/// Снимки общих компонентов ответа роли, сохранившихся после удаления UI карточек.
final class RoleReplyPlacesSnapshotTests: XCTestCase {

    /// Эталоны записаны (20.10.2026) и лежат в `__Snapshots__/`; дальше тест
    /// сверяет с ними вид. Перезаписать: `record = true` на один прогон.
    private var record: Bool { false }

    // MARK: - Один и тот же ответ роли

    private let deviceConfig: ViewImageConfig = .iPhone13Pro

    /// Текстовый вид ответа: его сервер кладёт в результат шага, в итог задачи
    /// и в переписку ролей.
    private static let textReply = """
    Проверочный образец ответа роли (карточка 19f57bc9): график рисуется одним \
    компонентом во всех экранах.

    ## Что изменилось

    - Блок графика конверта и блок графика виджета зовут один RoleChartBlock
    - Точки читаются и как label/value, и как x/y
    - Один цвет на все графики ответа роли вместо teal и красного

    | Проверка | Результат |
    | --- | --- |
    | RoleReplyChartTests | 6/6 |
    | RoleReplyRenderTests | 4/4 |
    | RoleReplyPreviewTests | 6/6 |

    ```widget
    {"type": "chart", "title": "Рисунков графика ответа роли", "kind": "bar", "unit": "шт", \
    "points": [{"label": "Было", "value": 2}, {"label": "Стало", "value": 1}]}
    ```
    """

    /// Тот же ответ в конверте блоков — его сервер разбирает для чата и
    /// комментария (`ChatStructuredOutputView`).
    private static let envelopeReply = """
    ```tf-json
    {"schema_version":1,"ok":true,"output":[{"type":"text","text":"Проверочный образец ответа роли (карточка 19f57bc9): график рисуется одним компонентом во всех экранах."},{"type":"heading","text":"Что изменилось","level":2},{"type":"list","items":["Блок графика конверта и блок графика виджета зовут один RoleChartBlock","Точки читаются и как label/value, и как x/y","Один цвет на все графики ответа роли вместо teal и красного"]},{"type":"table","title":"Проверки","columns":["Проверка","Результат"],"rows":[["RoleReplyChartTests","6/6"],["RoleReplyRenderTests","4/4"],["RoleReplyPreviewTests","6/6"]]},{"type":"chart","title":"Рисунков графика ответа роли","kind":"bar","unit":"шт","points":[{"label":"Было","value":2},{"label":"Стало","value":1}]}],"artifacts":[],"plan_artifact":null,"error":null,"next_hint":"Пять кадров — в отчёте этапа.","needs_human":false}
    ```
    """

    /// Подпись места над кадром: владелец должен видеть, где снято.
    private func place<V: View>(_ title: String, @ViewBuilder content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Text(title)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(TFSpacing.md)
        .background(Color.tfBackground)
    }

    /// Кадр по размеру экрана телефона (iPhone 13 Pro, 390×844): так видно,
    /// сколько ответа помещается на экране.
    private func snap(_ name: String, @ViewBuilder content: () -> some View) {
        assertSnapshot(of: content(), as: .image(layout: .device(config: deviceConfig)),
                       named: name, record: record)
    }

    /// 3. Переписка ролей — тело `RoleCoordinationCard` (свёрнутая группа на
    ///    экране раскрывается тапом, состояние снимку не подставить).
    func test03RoleCorrespondence() {
        snap("03-Переписка ролей") {
            place("3. Переписка ролей — вопрос и ответ") {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    Text("Вопрос").tfText(.meta)
                    RoleReplyMarkdown(text: "Сможешь одним и тем же ответом показать таблицу и график во всех пяти местах?")
                    Text("Ответ").tfText(.meta)
                    RoleReplyMarkdown(text: Self.textReply)
                }
            }
        }
    }

    /// Отдельно конверт блоков без обёртки чата: доказательство, что путь
    /// конверта рисует тот же график, что и текстовый путь.
    func test06StructuredEnvelope() {
        let json = Self.envelopeReply
            .replacingOccurrences(of: "```tf-json\n", with: "")
            .replacingOccurrences(of: "\n```", with: "")
        snap("06-Конверт блоков ответа") {
            place("Тот же ответ конвертом блоков (путь чата и комментария)") {
                ChatStructuredOutputView(json: json)
            }
        }
    }
}
