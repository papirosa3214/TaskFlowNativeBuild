# Проект переноса OpenUI в TaskFlow

11.12.2026. Состояние: проект для согласования; продуктовый код ещё не изменён.

## Результат

Нативные компоненты официальных демо внутри существующей ленты TaskFlow, с совместимыми схемами, действующими элементами ввода и галереей без вызова моделей. Матрица покрытия — `openui-component-matrix.md`. Перенос считается завершённым после реализации, целевых проверок, инкрементальной сборки и публикации в main. Внешний вид на устройстве требует отдельной приёмки владельца. Системные SwiftUI-контролы сохраняют нативное оформление Apple; схемы и поведение должны совпадать, а специализированные графики и ассеты сверяются с upstream отдельно.

Владелец уже разрешил iOS и необходимые изменения серверного адаптера. Все команды и проверки выполняются последовательно; одна сборка, jobs=4, без clean, без симулятора и установки.

## Рассмотренные варианты

1. Подключить официальный OpenUIIntelligentUI вместе с OpenUI/OpenUILang. Даёт готовые 50 нативных компонентов, но вычисляет язык и состояние на телефоне. Противоречит обязательной архитектуре TaskFlow; не выбран.
2. Расширить существующий серверный адаптер и нативный каталог внутри ChatWidgetView. Сохраняет тонкий клиент и поток сообщений, требует переноса визуальных реализаций и совместимых серверных схем. Предлагаемый вариант, соответствует разрешённому владельцем направлению.
3. Сделать только статические картинки или WebView. Не обеспечивает требуемый нативный интерактив; не выбран.

## Граница сервер / iOS

На сервере остаются OpenUI Lang, выражения, функции, bindings, проверка правил форм, запросы данных и предметные действия. iOS только раскладывает готовые узлы, рисует геометрию, принимает ввод и посылает события. Переключение вкладок, раскрытие popover, переворот flashcard, анимация и черновик поля — краткоживущее UI-состояние.

Долговременное состояние не заводится отдельным локальным хранилищем. Серверный ответ имеет приоритет. Никаких новых моделей, alias, сервисов, фоновых заданий, карточек и веток.

## Совместимость и доставка дерева

- Старые `widget component/props/widget_index`, 24 текущих вида и обычная ограда `openui` сохраняют свой контракт.
- Новые библиотеки имеют разные схемы для одинаковых имён (Card, Row, Table, Quote). Библиотека указывается явно в серверном контракте; определение по догадке запрещено.
- Новый каталог передаёт готовое дерево нативных узлов внутри существующего widget-конверта. Узел имеет стабильный id экземпляра (block_id + путь в дереве + source componentId + ключ элемента @Each), имя, готовые props и вложенные узлы. Две ссылки на одну декларацию создают разные экземпляры; ключ не строится из меняющегося текста. В iOS нет второго парсера OpenUI Lang, нового транспорта или отдельного состояния чата.
- Имена и порядок параметров исходных компонентов сохраняются в серверных каталогах. Прежние схемы TaskFlow не переименовываются.
- Сырой AST, исполняемые выражения и секреты на телефон не передаются. Сервер возвращает только значения, ссылки на разрешённые события и диагностируемые ошибки.
- Нажатие или изменение связанного поля передаётся серверу с идентификатором блока и узла. Сервер проверяет принадлежность сообщения, ревизию, наличие события и тип значения. Произвольный код и произвольный вызов инструмента из UI не допускаются.
- Реальные действия подключённых приложений проходят существующее durable action core. Демо-данные явно помечены и не выдаются за результат реального запроса/бронирования/платежа.

## Конкретное дополнение wire-контракта

Один добавочный виджет `openui`, версия схемы 1, сохраняет внешний конверт v1. Пример props:

```json
{"type":"openui","version":1,"library":"intelligent","revision":0,"root":{"id":"root/0:input","name":"Input","props":{"value":"Москва","label":"Город"},"bindings":{"value":"city"}}}
```

Сервер принимает событие существующего сообщения, например `{block_id, node_id, revision:0, request_id, event:"change", value:"Казань"}`. При успехе возвращает подтверждённые props и `revision:1`. При повторном request_id возвращает тот же результат; при устаревшей ревизии — conflict и актуальный снимок. Клиент сохраняет более новый черновик, пока летит ответ на предыдущий ввод; запросы ввода идут последовательно с объединением ожидающих изменений. Серверный ответ не затирает неподтверждённые символы.

Для сохранения значений после загрузки истории предлагается **одна новая таблица `chat_openui_state`** в существующей БД: ключ message_id/block_id, library, schema_version, revision, state_json, обработанные request_id и timestamps; удаление вместе с сообщением. Отдельных сервисов и фоновых задач нет. Создание таблицы требует прямого решения владельца по его правилу новых сущностей; до решения миграция и зависящий от неё код не пишутся.

Обычная ограда `openui` сохраняет прежний статический каталог. Новые каталоги выбираются явно через метаданные библиотеки, без автоматического угадывания по root. Конкретный синтаксис метаданных фиксируется одним серверным парсером и shared fixtures перед реализацией; старый путь от этого не расширяет права.

`Query` и `Mutation` совместимы лишь при наличии разрешённого серверного провайдера. Если соответствующего провайдера нет, возвращается явная ошибка unsupported. Новые интеграции с Postgres sales, OpenF1, trivago, оплатами или бронированиями в перенос визуальных компонентов не входят. Данные и citations в галерее фиксированы и помечены как демонстрационные.

## Стриминг

Остаётся действующее правило: незакрытая программа не исполняется, готовые блоки поступают в прежний поток. Прогрессивное выполнение незавершённых выражений не добавляется. После готовности программы новый узел идёт тем же путём в живом ответе и истории; block_id/widget_index не пересчитываются на телефоне.

Обязательные проверки: обрыв на каждом интересующем фрагменте программы, text → widget → text, несколько блоков, ошибочный блок перед валидным, повторная загрузка истории, стабильность идентификаторов и отсутствие дублирования. Старые session и role transport не объединяются.

## Нативные компоненты

- Intelligent UI: 50 узлов — layout, текст, inputs, media/data, play и drawing. По возможности используются существующие представления TaskFlow и системные контролы SwiftUI. Чистым системным контролам не добавляются собственные декоративные настройки.
- Dashboard: отдельный каталог. KPI и тренды, несколько серий, area/pie/donut/scatter, фильтры, таблицы с типами колонок, интервалы, распределения, waterfall/treemap/funnel/flow/cohorts и карты. Расчёт итогов, сортировка предметных данных и Query остаются на сервере.
- AppLess, F1, Trip Planner, HN Times: собственные составные компоненты и специализированные представления из просмотренных каталогов. Семантика commentId, источники цитат, данные отелей и спортивная статистика разрешаются сервером. Визуально похожая общая карточка не считается реализацией специализированного компонента.
- YouTube/HtmlView не объявляются нативными SwiftUI-компонентами. В официальном SwiftUI-каталоге их тоже нет; этот пробел остаётся явно отмеченным в матрице.
- Доступность: Dynamic Type, VoiceOver, Reduce Motion, понятные подписи кнопок и ошибок. Обновления виджета не сбрасывают черновик пользователя без серверной смены ревизии.
- MIT/ISC и ссылки на точные upstream commits сохраняются при переносе кода и геометрии.

## Галерея

Постоянный экран «Компоненты OpenUI» в существующих настройках. В нём поиск по библиотеке/компоненту, светлая и тёмная тема, исходные данные примера, пустое/ошибочное/готовое состояние и сброс примера. Вызовов моделей нет.

Каждый реализованный вид имеет пример. Составные примеры покрывают публичные каталоги шести приложений и документированные сценарии трёх закрытых стендов. Полное воспроизведение закрытых стендов не заявляется. Для связанных выражений галерея обращается к тому же серверному UI-адаптеру; при недоступном сервере показывает явную ошибку, а не вычисляет результат на телефоне. Обычные визуальные примеры доступны из локальных готовых fixtures. Галерея не исполняет реальные внешние действия.

В существующую систему подсказок добавляется описание входа в галерею; оно говорит только о доступных функциях.

## Порядок реализации и проверки

1. Зафиксировать архитектурное дополнение и точные пути в реестрах работ. Создать целевые тесты схем и дерева; подтвердить RED на старом коде.
2. Добавить серверные каталоги с явным выбором библиотеки и сериализацию готовых узлов. Проверить GREEN, ограничения глубины/размера, неизвестные имена и несовместимые props.
3. Добавить нативные layout/text/media/input/drawing компоненты в действующий ChatWidgetView. Проверить декодирование и стабильную идентичность host-тестами без симулятора.
4. Реализовать серверный цикл UI-событий и проверки принадлежности/ревизии. RED → GREEN для bindings, правил форм, повторного нажатия и ошибки доставки. Query/Mutation не дают UI дополнительных прав.
5. Добавить Dashboard и специализированные компоненты демо, по группам. Матрица меняет статус только после готовой реализации и целевой проверки.
6. Добавить галерею и fixtures; проверить покрытие каталога реальными примерами и подсказку.
7. Выполнить целевые проверки стриминга/истории, design-system guard и инкрементальную сборку Xcode. Полные тестовые прогоны запрещены.
8. Ревью свежего diff; отдельный коммит своих изменений, push main в GitHub и зеркало. Сервер: idle → backup БД → штатная сборка → перезапуск → health и затронутый API.

## Проверяемые ограничения исследования

Все девять официальных страниц доступны по HTTP; прочитаны публичные каталоги и основные исходники шести отдельных приложений, JSON-схемы Intelligent UI и Dashboard. Модельные запросы и действия в демо не запускались.

Полный исходник private demo gateway (Chat/Compare/OpenUI vs JSON) в публичном дереве отсутствует. Его нельзя считать изученным или обещать побитовое воспроизведение. В этих трёх случаях проверяются доступные страницы, публичные библиотеки и документированное поведение.

Предписанный скрипт базы знаний `~/kb/kb_query.py` отсутствует. Доступ к серверу работает через ssh alias maksim; LAN-доступ 192.168.1.110 с текущим ключом отклонён. Живой checkout обнаружен как New-Todoist-live; это проверено чтением его исходников и git status, а не переименованием.

Исходная сборка main 47725dabf: SUCCESS, 162.3 с. Проверка переноса и публикация ещё впереди.

---

# OpenUI → TaskFlow: матрица компонентов

Срез 11.12.2026. Это результат исследования и проект переноса; новые компоненты ещё не реализованы.

## Подтверждённое состояние TaskFlow

- iOS: `/Users/max/Проекты/TaskFlowNativeBuild`, main `47725dabf`, совпадал с origin/main при начале проверки.
- Сервер: действующий checkout `/home/maksim/Проекты/New-Todoist-live`; прежний `New-Todoist` содержит только документы.
- `@openuidev/lang-core@1.2.1` на сервере. `openUI.ts` принимает готовые данные, запрещает state, Query/Mutation и выражения.
- Единственный путь iOS: `ChatMessageV1RenderBridge` → `ChatWidgetView`; белый список в `AgentComponentRegistry.drawnWidgetKinds`.
- Уже есть 24 вида: weather, metrics, progress, checklist, card, chart, status_board, bars_list, chain, ladder, timeline, calendar_grid, heatmap, compare, table, map, route, secret_form, image, panel, tabs, form, buttons, action_form.
- chart сейчас принимает points{x,y}, kind bar|line; это не схема Chart Intelligent UI и не TimeSeries Dashboard.
- form принимает name/label/kind(text|number|select), отправляет текст в чат. Это не связанная реактивная Form OpenUI.
- Существующая Debug-галерея открывается через TASKFLOW_WIDGET_GALLERY_PREVIEW; сейчас это ограниченный старый набор и состояния, не каталог OpenUI.

## Официальные демо

Каталог содержит семь featured-проектов и два playground. Community-проекты перечислены отдельно и не считаются официальными. [Источник каталога](https://github.com/thesysdev/openui/blob/1d57534909714a1006ad5614444a6bfb3532dc1d/docs/lib/demo-projects.ts).

| Демо | Исходники и зафиксированный commit | Каталог / особенность |
|---|---|---|
| Sales Dashboard | [openui-sales-dashboard@6177ca297acb](https://github.com/thesysdev/openui-sales-dashboard/tree/6177ca297acbf61ba9df0edae1ab3fc505c101e7) | dashboard-library; Query к Postgres выполняется сервером |
| Open Intelligent UI | [open-intelligent-ui@068982d31356](https://github.com/thesysdev/open-intelligent-ui/tree/068982d3135664386641faab7f2c31feebb1969f) | intelligent-ui-library + SearchImage, Map, MapMarker; композиции и интерактив |
| AppLess | [appless@b58b8fe333cc](https://github.com/thesysdev/appless/tree/b58b8fe333cc57299881aae071600d780ec3188f) | React Native Cupertino/Material; общий контракт, действия демо симулируются |
| F1 Dashboard | [openui-f1-dashboard@278fe1b030d0](https://github.com/thesysdev/openui-f1-dashboard/tree/278fe1b030d0274600a458beb071a08831bd4bfd) | реестр F1 + подмножество react-ui/genui-lib; специализированные графики и ассеты |
| Trip Planner | [openui-trip-planner@1247841a3818](https://github.com/thesysdev/openui-trip-planner/tree/1247841a3818226312db99b894a227f5b5bce487) | собственные spreads, chat-schema, itinerary; фотографии, отели и карты |
| The HN Times | [hntimes@8ddf7940cd13](https://github.com/thesysdev/hntimes/tree/8ddf7940cd1337f9457ea925d0c78f0341bad448) | газетный каталог, источники цитат по commentId, ThreadMap |
| OpenUI Chat | [Hosted](https://www.openui.com/demo/chat); public docs gateway | Полный исходник gateway отсутствует в публичном дереве; HTTP-страница проверена, генерация и платные запросы не запускались |
| Compare | [Hosted](https://www.openui.com/demo/compare); public docs gateway | Полный исходник gateway отсутствует в публичном дереве; HTTP-страница проверена, генерация и платные запросы не запускались |
| OpenUI vs JSON | [Hosted](https://www.openui.com/demo/openui-vs-json); public docs gateway | Полный исходник gateway отсутствует в публичном дереве; HTTP-страница проверена, генерация и платные запросы не запускались |

Все девять страниц ответили HTTP 200. Это проверка доступности и содержимого страницы, не интерактивная или визуальная приёмка.

## Intelligent UI — 50 компонентов

SwiftUI-пакет `OpenUIIntelligentUI` существует и работает через `OpenUI`/`OpenUILang`. Прямое подключение runtime переносит разбор, bindings и вычисления на клиент; для действующей архитектуры нужен перенос визуальных компонентов с серверным вычислением.

| Компонент | Сигнатура upstream | Что есть сейчас / разрыв |
|---|---|---|
| Col | `Col(children: Node[], gap?: number, align?: "start" \| "center" \| "end" \| "stretch")` | panel: только вертикальная компоновка, другая схема |
| Row | `Row(children: Node[], gap?: number, align?: "start" \| "center" \| "end" \| "stretch", justify?: "start" \| "center" \| "end" \| "between", wrap?: boolean)` | Нет отдельной совместимой строки |
| Box | `Box(children?: Node[], direction?: "row" \| "col", gap?: number, padding?: number, background?: Color, radius?: Radius, border?: boolean, width?: Length, height?: Length, flex?: number, align?: "start" \| "center" \| "end" \| "stretch", justify?: "start" \| "center" \| "end" \| "between", wrap?: boolean)` | Нет схемы размеров/flex/padding |
| Grid | `Grid(children: Node[], columns?: number, minChildWidth?: number, gap?: number)` | Нет общего адаптивного grid |
| Card | `Card(children: Node[], variant?: "outline" \| "soft", gap?: number, padding?: number)` | card: готовые поля вместо children; нужна совместимость |
| Carousel | `Carousel(children: Node[], itemWidth?: number, gap?: number)` | Нет карусели составных блоков |
| Popover | `Popover(trigger: string \| Node[], content: string \| Node[])` | Нет компонента в каталоге |
| Divider | `Divider()` | Нет в каталоге |
| Spacer | `Spacer()` | Нет в каталоге |
| Title | `Title(text: string, size?: "sm" \| "md" \| "lg" \| "xl" \| "2xl" \| "3xl", color?: Color)` | Текст заголовка есть внутри блоков; нет самостоятельного узла |
| Text | `Text(text: string \| Node[], size?: "xs" \| "sm" \| "md" \| "lg", color?: Color, weight?: "normal" \| "medium" \| "semibold", italic?: boolean, lineThrough?: boolean, tabularNums?: boolean, maxLines?: number)` | Markdown есть в текстовом блоке; нет inline Node[] |
| Caption | `Caption(text: string, color?: Color)` | Текстовый токен есть, нет узла |
| Label | `Label(text: string)` | Подписи формы есть, нет узла |
| Badge | `Badge(text: string, color?: "neutral" \| "info" \| "success" \| "warning" \| "danger" \| "purple" \| "pink", icon?: string)` | Статусы есть, нет совместимой схемы |
| Link | `Link(text: string, url: string)` | Ссылки существуют; нужен узел |
| List | `List(items: (string \| ListItem)[], marker?: "bullet" \| "number" \| "none", timeline?: boolean)` | Нужен узел с marker/timeline |
| ListItem | `ListItem(title: string, description?: string, marker?: string, children?: Node[])` | Нужны составные дети и marker |
| Markdown | `Markdown(text: string)` | Существующий рендерер; подключить узлом без изменения шрифтов |
| Quote | `Quote(text: string, cite?: string)` | Нет совместимого узла |
| Code | `Code(code: string, language?: string)` | Markdown code существует; подключить узлом |
| Math | `Math(tex: string, inline?: boolean)` | Нет формул; upstream Swift также показывает TeX текстом |
| Button | `Button(label: string, action?: ActionExpression, variant?: "solid" \| "outline" \| "soft" \| "ghost", color?: "primary" \| "danger" \| "success", size?: "sm" \| "md" \| "lg", icon?: string, disabled?: boolean, block?: boolean)` | buttons: только отправка подписи, нет ActionExpression |
| IconButton | `IconButton(icon: string, action?: ActionExpression, label?: string, variant?: "outline" \| "ghost" \| "solid")` | Нет совместимого узла |
| Pressable | `Pressable(children: Node[], action?: ActionExpression, selected?: boolean, padding?: number, background?: Color, radius?: Radius)` | Нет узла с action/selected/children |
| Input | `Input(value: $binding<string \| number>, label?: string, type?: "text" \| "number", placeholder?: string, rules?: Rules)` | form text/number, нет binding/rules |
| TextArea | `TextArea(value: $binding<string>, label?: string, placeholder?: string, rows?: number, rules?: Rules)` | Нет многострочного поля в widget-form |
| Select | `Select(value: $binding<string>, options: (string \| {value: string, label: string})[], label?: string, placeholder?: string, rules?: Rules)` | form select, строковые options; нет object value/label и bindings |
| SegmentedControl | `SegmentedControl(value: $binding<string>, options: (string \| {value: string, label: string})[], block?: boolean)` | tabs есть; нет независимого выбора значения |
| Slider | `Slider(value: $binding<number>, min: number, max: number, step?: number, label?: string, unit?: string, marks?: {value: number, label: string}[])` | Нет в widget-form |
| Checkbox | `Checkbox(checked: $binding<boolean>, label: string, lineThrough?: boolean, rules?: Rules)` | checklist есть, но иная схема и семантика |
| RadioGroup | `RadioGroup(value: $binding<string>, options: (string \| {value: string, label: string, description?: string})[], label?: string, variant?: "list" \| "pills" \| "cards", rules?: Rules)` | Нет совместимой группы |
| DatePicker | `DatePicker(value: $binding<string>, label?: string, min?: string, max?: string, rules?: Rules)` | Нет редактирования даты в widget-form |
| Timer | `Timer(seconds: $binding<number>, label?: string)` | Нет обратного отсчёта |
| Form | `Form(children: Node[])` | form отправляет текст в чат; bindings/rules/children отсутствуют |
| Image | `Image(src: string, alt: string, aspectRatio?: number, radius?: Radius, fit?: "cover" \| "contain")` | image есть; проверить src/fit/aspectRatio/radius |
| Icon | `Icon(name: string, size?: "sm" \| "md" \| "lg" \| "xl", color?: Color)` | TFActionIcon/Lucide есть; нужен безопасный каталог допустимых имён |
| Table | `Table(columns: string[], rows: any[][])` | table есть, другое представление данных; адаптировать на сервере |
| Chart | `Chart(type: "bar" \| "line" \| "area" \| "pie" \| "donut" \| "scatter", data: Record<string, string \| number>[], x?: string, series?: string[], format?: "number" \| "percent", stacked?: boolean, height?: number)` | bar/line points; нет area/pie/donut/scatter, нескольких серий и tooltip |
| Flashcard | `Flashcard(front: string \| Node[], back: string \| Node[], hint?: string)` | Нет |
| Celebration | `Celebration(when: boolean)` | Нет; учитывать Reduce Motion |
| Svg | `Svg(children: (Circle \| Ellipse \| Rect \| Line \| Path \| Polyline \| Polygon \| SvgText \| G)[], viewBox: string, label?: string, width?: Length, height?: Length)` | Нет нативного векторного дерева; HTML не использовать |
| Circle | `Circle(cx: number, cy: number, r: number, fill?: Color, stroke?: Color, strokeWidth?: number, opacity?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| Ellipse | `Ellipse(cx: number, cy: number, rx: number, ry: number, fill?: Color, stroke?: Color, strokeWidth?: number, opacity?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| Rect | `Rect(x: number, y: number, width: number, height: number, fill?: Color, stroke?: Color, strokeWidth?: number, opacity?: number, rx?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| Line | `Line(x1: number, y1: number, x2: number, y2: number, stroke?: Color, strokeWidth?: number, opacity?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| Path | `Path(d: string, fill?: Color, stroke?: Color, strokeWidth?: number, opacity?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| Polyline | `Polyline(points: string, fill?: Color, stroke?: Color, strokeWidth?: number, opacity?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| Polygon | `Polygon(points: string, fill?: Color, stroke?: Color, strokeWidth?: number, opacity?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| SvgText | `SvgText(text: string, x: number, y: number, size?: number, fill?: Color, anchor?: "start" \| "middle" \| "end", weight?: "normal" \| "medium" \| "semibold")` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |
| G | `G(children: (Circle \| Ellipse \| Rect \| Line \| Path \| Polyline \| Polygon \| SvgText)[], transform?: string, opacity?: number)` | Нет нативного узла SVG; геометрия рендерится клиентом, без вычисления предметных данных |

## Dashboard — схемы из исходников

В активном каталоге 45 компонентов. SearchFilter существует в исходниках, но не включён в `filters.components` и, следовательно, не входит в активный каталог. Проверены `lib/library.tsx`, `registeredGroups.ts` и `filters/index.ts`.

| Компонент | Поля схемы upstream | Текущая опора / недостающее |
|---|---|---|
| Bars | `labels, series, format, orientation, stacked, goodWhen, references, diverging` | Есть визуальная опора, схема несовместима |
| Distribution | `labels, mins, q1s, medians, q3s, maxes, format` | Нет совместимого компонента |
| Dumbbell | `labels, before, after, format, beforeLabel, afterLabel, goodWhen` | Нет совместимого компонента |
| Intervals | `labels, estimates, lows, highs, format, baseline, baselineLabel, goodWhen` | Нет совместимого компонента |
| Leaderboard | `labels, values, format, previous, goodWhen, limit` | Есть визуальная опора, схема несовместима |
| Donut | `labels, values, format, centerLabel, previous` | Нет совместимого компонента |
| SegmentedBar | `labels, values, format, previous` | Нет совместимого компонента |
| Treemap | `labels, values, format, previous, groups` | Нет совместимого компонента |
| Waterfall | `labels, values, format, endLabel, goodWhen, subtotals` | Нет совместимого компонента |
| ChipFilter | `value, options, label` | Нет совместимого компонента |
| CompareToggle | `label, defaultOn, value, options` | Нет совместимого компонента |
| DateRangeFilter | `value, options, label` | Нет совместимого компонента |
| FilterBar | `filters` | Нет совместимого компонента |
| MultiSelectFilter | `value, options, label` | Нет совместимого компонента |
| PeriodPicker | `value, options` | Нет совместимого компонента |
| SearchFilter | `value, placeholder` | Не зарегистрирован в активной библиотеке; не считать обязательным компонентом |
| SelectFilter | `value, options, label` | Нет совместимого компонента |
| Flow | `from, to, values, format, previous` | Нет совместимого компонента |
| Funnel | `labels, values, format, previous, shape, segments, basis` | Нет совместимого компонента |
| GeoMap | `region, labels, values, format, previous, goodWhen, limit, view` | Нет совместимого компонента |
| PointMap | `region, labels, lats, lons, values, format, previous, goodWhen, groups, valueLabel` | Есть визуальная опора, схема несовместима |
| Goal | `label, value, target, format, pace, goodWhen, previous` | Нет совместимого компонента |
| KeyValue | `label, value, format, previous, goodWhen` | Есть визуальная опора, схема несовместима |
| KeyValues | `rows` | Есть визуальная опора, схема несовместима |
| Kpi | `label, value, format, previous, goodWhen, hint, chart, tone` | Есть визуальная опора, схема несовместима |
| Kpis | `items` | Есть визуальная опора, схема несовместима |
| Progress | `target` | Есть визуальная опора, схема несовместима |
| Split | `labels, values` | Нет совместимого компонента |
| Stat | `value, format, previous, goodWhen, label` | Есть визуальная опора, схема несовместима |
| States | `states` | Есть визуальная опора, схема несовместима |
| Trend | `values, previous` | Нет совместимого компонента |
| Cohorts | `cohorts, periods, values, sizes, format, view, showValues` | Нет совместимого компонента |
| Heatmap | `rows, columns, values, format, showValues, midpoint, view` | Есть визуальная опора, схема несовместима |
| Scatter | `labels, xs, ys, xLabel, yLabel, xFormat, yFormat, sizes, groups, references, sizeLabel, quadrants` | Нет совместимого компонента |
| Card | `title, content, width, subtitle, controls` | Есть визуальная опора, схема несовместима |
| Dashboard | `children` | Есть визуальная опора, схема несовместима |
| Row | `items, height` | Есть визуальная опора, схема несовместима |
| Section | `title, rows, description` | Есть визуальная опора, схема несовместима |
| Column | `label, values, kind, format, tones, goodWhen, total` | Нет совместимого компонента |
| Table | `columns, pageSize, totals, search, groupBy` | Есть визуальная опора, схема несовместима |
| Marker | `label, at` | Нет совместимого компонента |
| Reference | `label, value, axis` | Нет совместимого компонента |
| Series | `name, values, previous, mark, lows, highs` | Нет совместимого компонента |
| SmallMultiples | `labels, series, type, format, columns` | Нет совместимого компонента |
| StatusTimeline | `labels, periods, states` | Нет совместимого компонента |
| TimeSeries | `labels, series, type, format, stacked, references, goodWhen, markers, curve, forecastFrom` | Есть визуальная опора, схема несовместима |

## Каталоги отдельных демо

Имена относятся к разным библиотекам. Ниже — компоненты и параметры из публичных исходников; совпадение названий с TaskFlow не означает совместимость. Статус до переноса: совместимый нативный узел отсутствует; существующие image/map/route/text/chart/form служат только визуальной опорой.

| Библиотека | Компонент | Параметры / источник |
|---|---|---|
| F1 | DriverAvatar | driver, photo; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L86) |
| F1 | TeamLogo | составная/общая schema; см. исходник; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L103) |
| F1 | TeamChip | составная/общая schema; см. исходник; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L114) |
| F1 | CircuitMap | circuit; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L121) |
| F1 | CountryFlag | country; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L136) |
| F1 | CarSilhouette | view; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L150) |
| F1 | Car3D | составная/общая schema; см. исходник; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L163) |
| F1 | Helmet | составная/общая schema; см. исходник; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L173) |
| F1 | Mascot | mood; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-genui.tsx#L183) |
| F1 | GapChart | reference; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L158) |
| F1 | RaceTrace | составная/общая schema; см. исходник; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L197) |
| F1 | LapTimes | составная/общая schema; см. исходник; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L217) |
| F1 | RankedBars | measure, top, data, format; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L256) |
| F1 | HeadToHeadBars | drivers, data; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L348) |
| F1 | StintBar | top, data; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L370) |
| F1 | ChampionshipProgress | mode; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L398) |
| F1 | StatCallout | label, value, unit, note, driver; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L419) |
| F1 | Sparkline | driver, data, labels; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-charts-genui.tsx#L435) |
| F1 | FollowUpItem | text, subject; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-follow-ups.tsx#L32) |
| F1 | FollowUpBlock | items; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-follow-ups.tsx#L43) |
| F1 | SpotlightItem | text, subject; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-follow-ups.tsx#L73) |
| F1 | Spotlight | items; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-follow-ups.tsx#L81) |
| F1 | Table | columns, start; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-table.tsx#L16) |
| F1 | TextContent | text, size; [schema](https://github.com/thesysdev/openui-f1-dashboard/blob/278fe1b030d0274600a458beb071a08831bd4bfd/src/components/f1-text.tsx#L20) |
| HN Times | Quote | commentId, excerpt; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L20) |
| HN Times | Term | term, definition; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L31) |
| HN Times | Side | label, summary, quotes; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L42) |
| HN Times | Question | question, commentId; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L53) |
| HN Times | Resource | name, note, url, commentIds; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L64) |
| HN Times | ResourceGroup | title, items; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L77) |
| HN Times | Fact | value, label, commentId; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L87) |
| HN Times | Event | when, what, commentId; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L99) |
| HN Times | Person | commentId, about; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L111) |
| HN Times | Prose | text, cites, terms; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L124) |
| HN Times | PullQuote | commentId, excerpt; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L142) |
| HN Times | Exchange | quotes; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L153) |
| HN Times | Positions | question, sides; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L163) |
| HN Times | ArticleSummary | title, items; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L179) |
| HN Times | ArticleQuote | text; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L190) |
| HN Times | KeyPoints | title, items; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L199) |
| HN Times | OpenQuestions | items; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L209) |
| HN Times | ReadingList | groups; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L218) |
| HN Times | LeadArt | src, caption, credit; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L229) |
| HN Times | FactBox | title, facts; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L241) |
| HN Times | Timeline | title, events; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L252) |
| HN Times | Cast | title, people; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L262) |
| HN Times | VoxPop | question, quotes; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L272) |
| HN Times | Correction | claim; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L283) |
| HN Times | Section | title, blocks; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L312) |
| HN Times | Headline | kicker, title, dek; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L324) |
| HN Times | ThreadMap | comments, id, parent, depth, hours; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L336) |
| HN Times | Lede | text, cites; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L353) |
| HN Times | Story | blocks; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L364) |
| HN Times | Sidebar | blocks; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L385) |
| HN Times | Colophon | составная/общая schema; см. исходник; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L404) |
| HN Times | Edition | blocks; [schema](https://github.com/thesysdev/hntimes/blob/8ddf7940cd1337f9457ea925d0c78f0341bad448/components/paper/library.tsx#L411) |
| AppLess | CardHeader | title, subtitle; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L232) |
| AppLess | TextContent | text, style; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L239) |
| AppLess | TextCallout | variant, title; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L250) |
| AppLess | ListItem | title, subtitle, leading, trailing; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L262) |
| AppLess | Toggle | title, on, icon, subtitle; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L276) |
| AppLess | ListBlock | items, header; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L289) |
| AppLess | KVList | rows, header; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L300) |
| AppLess | HeroStat | value, label, sublabel; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L312) |
| AppLess | StatTiles | items; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L324) |
| AppLess | ImageBlock | src, caption; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L342) |
| AppLess | PhotoGrid | images; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L350) |
| AppLess | Bubbles | messages; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L358) |
| AppLess | Chips | labels; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L375) |
| AppLess | TabItem | label, children; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L383) |
| AppLess | Tabs | items; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L393) |
| AppLess | MapView | placeName, zoom; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L402) |
| AppLess | Series | category, values; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L414) |
| AppLess | BarChart | variant; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L428) |
| AppLess | HorizontalBarChart | variant; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L436) |
| AppLess | LineChart | variant; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L443) |
| AppLess | AreaChart | variant; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L450) |
| AppLess | PieChart | labels, values, variant, appearance; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L457) |
| AppLess | Input | name, placeholder, type, value; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L470) |
| AppLess | TextArea | name, placeholder, rows, value; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L483) |
| AppLess | DatePicker | name, mode, value; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L496) |
| AppLess | SelectItem | value, label; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L508) |
| AppLess | Select | name, items, placeholder, value, size; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L515) |
| AppLess | Slider | name, variant, min, max, step, defaultValue, label, value; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L529) |
| AppLess | FormControl | label, input, hint; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L546) |
| AppLess | Button | label, variant, type, size; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L557) |
| AppLess | Buttons | buttons, direction; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L570) |
| AppLess | Form | name, fields; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L580) |
| AppLess | Card | children; [schema](https://github.com/thesysdev/appless/blob/b58b8fe333cc57299881aae071600d780ec3188f/src/appless/ui/contract.tsx#L616) |
| Intelligent extensions | SearchImage | query, aspectRatio; [schema](https://github.com/thesysdev/open-intelligent-ui/blob/068982d3135664386641faab7f2c31feebb1969f/src/lib/components/search-image.tsx#L102) |
| Intelligent extensions | MapMarker | label, lat, lng, category, icon; [schema](https://github.com/thesysdev/open-intelligent-ui/blob/068982d3135664386641faab7f2c31feebb1969f/src/lib/components/map/map.tsx#L64) |
| Intelligent extensions | Map | markers, route, height; [schema](https://github.com/thesysdev/open-intelligent-ui/blob/068982d3135664386641faab7f2c31feebb1969f/src/lib/components/map/map.tsx#L77) |
| Trip spreads | Pen | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Dish | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Stop | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Side | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Item | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Tile | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Hotel | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Option | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | When | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Pick | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Bleed | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Split | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Trio | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Sentence | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Route | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Quote | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Versus | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Price | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Checklist | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Mosaic | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Stays | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Question | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Picks | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Dates | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Next | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Book | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Map | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip spreads | Itinerary | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Print | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Place | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Hotel | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Option | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | When | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Pick | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Stop | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Dish | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Side | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Item | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Headline | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Pull | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Heading | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Text | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Prints | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Places | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Hotels | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Map | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Spot | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Choices | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Plan | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Replan | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | FollowUps | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Question | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Picks | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Dates | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Route | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Dishes | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Versus | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Price | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Checklist | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |
| Trip chat | Chat | [Общая schema](https://github.com/thesysdev/openui-trip-planner/blob/1247841a3818226312db99b894a227f5b5bce487/src/app/planner/chat/chat-schema.ts); составные props и параметры описаны там, переноса ещё нет |

Публичный Open Intelligent UI также имеет дополнительные chess/coach-каталоги. В этой версии матрицы их полные схемы ещё не разобраны; полнота всех дополнительных режимов этого приложения не заявляется.
## Проверки и ограничения

- Исходная инкрементальная Release-сборка Xcode: SUCCESS, 162.3 с, jobs=4, build_device, CODE_SIGNING_ALLOWED=NO. Одна сборка; без clean, без установки и симулятора. После завершения xcodebuild и swift-frontend отсутствуют.
- Проверка относится к исходному main, не к ещё не написанному переносу.
- Исходный `Tools/test_chat_message_v1_render_bridge.py`: 20 тестов, 19 PASS, один FAIL — ожидание 17 типов при текущих 24. Поведенческие проверки порядка, идентичности и пустого streaming text прошли. Тесты после переноса ещё не выполнялись.
- Совпадение внешнего вида, нажатия на устройстве, сохранность стриминга после переноса пока не проверены.
- Изменения кода и публикация в рамках переноса ещё не выполнены.
- Запрос базы знаний по предписанному пути невозможен: ~/kb/kb_query.py отсутствует. Это не означает отсутствия самой базы.

## Команда исходной сборки

```sh
xcodebuildmcp device build \
  --project-path /Users/max/Проекты/TaskFlowNativeBuild/TaskFlow.xcodeproj \
  --scheme TaskFlow --configuration Release \
  --derived-data-path /Users/max/Проекты/TaskFlowNativeBuild/build_device \
  --prefer-xcodebuild \
  --json '{"extraArgs":["-jobs","4","CODE_SIGNING_ALLOWED=NO"]}'
```

Результат: Build succeeded, 162.3 с. После завершения активных xcodebuild и swift-frontend нет. Лог сохранён в рабочем каталоге исследования; исходники приложения не изменялись.

## Источники

[SwiftUI library](https://github.com/thesysdev/openui/blob/1d57534909714a1006ad5614444a6bfb3532dc1d/packages/libraries/intelligent-ui-swift/README.md), [SwiftUI spec](https://github.com/thesysdev/openui/blob/1d57534909714a1006ad5614444a6bfb3532dc1d/packages/libraries/intelligent-ui-swift/Tests/OpenUIIntelligentUITests/Fixtures/expected-spec.json), [Dashboard](https://github.com/thesysdev/openui/blob/1d57534909714a1006ad5614444a6bfb3532dc1d/packages/libraries/dashboard/README.md), [Gateway availability](https://github.com/thesysdev/openui/blob/1d57534909714a1006ad5614444a6bfb3532dc1d/docs/README.md).
