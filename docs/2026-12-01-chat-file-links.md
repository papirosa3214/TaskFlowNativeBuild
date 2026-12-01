# Файловые ссылки в чате: путь в ответе роли открывает файл

Дата: 01.12.2026. Поручение владельца: «файлы выглядят ссылками с иконками, но
не открываются — давай сделаем как положено».

## Что было

- Сервер в готовых блоках размечал ссылками только `http(s)`-адреса
  (`src/lib/markdownToTiptap.ts`, `withAutolink`), путь оставался обычным текстом.
- Клиент рисовал чип с иконкой и цветом языка по одной лишь видимости пути
  (`Sources/Chat/Feed/ChatLinkPresentation.swift`), но кликабельный URL ставился
  только при наличии `linkHref` (`Sources/Chat/Output/RoleReplyMarkdown.swift`).
- Обработчик `openURL` знал только `note://` и `task://`
  (`Sources/App/Navigation/RootShellView.swift`), остальное уходило системе.

Итог: чип выглядел ссылкой и молча не срабатывал.

## Что сделано

### Сервер (`~/Проекты/New-Todoist-live`, ветка main)

| Файл | Что делает |
| --- | --- |
| `server/src/lib/filePathLinks.ts` | путь в тексте → прогон с mark `link` и адресом `filepath:<путь>[:<строка>]`; код в ограде и готовые ссылки не трогаются, начертание родителя переносится на куски пути |
| `server/src/lib/fileTargetResolve.ts` | путь → `project` / `host` / `server` только внутри известных корней (папки проектов, `machines.allowed_roots`, репозиторий сервера, папка ролей) |
| `server/src/routes/files.ts` | `GET /api/files/resolve` (что за файл) и `GET /api/files/text` (текст; файл машины — через хост операцией `read`, только владельцу) |
| `server/src/lib/chatBlocks.ts` | разметка путей подключена к тексту и ячейкам таблиц |

Тесты: `server/test/filePathLinks.test.ts`, `server/test/fileTargetResolve.test.ts`
— 32/32 вместе с прежними `chatBlocks`, `chatBlocksAutolink`, `projectFiles`.
`npx tsc --noEmit` чисто.

### Клиент (`/Users/max/Проекты/TaskFlowNativeBuild`)

| Файл | Что делает |
| --- | --- |
| `Sources/Chat/Panels/ChatMaterialDestination.swift` | новый исход `.file(path:line:)`: `filepath:` узнаётся наравне с `note://` и `task://`; `filepath://host/…`, путь с пробелом и пустой — отказ |
| `Sources/Chat/Feed/ChatLinkPresentation.swift` | чип файла для `filepath:` — тот же значок и цвет по языку |
| `Sources/Core/Models/ChatFileTarget.swift` (новый) | ответы сервера: `ChatFileResolve`, `ChatFileText` |
| `Sources/Core/Networking/APIClient+ChatFiles.swift` (новый) | вызовы `/files/resolve` и `/files/text` |
| `Sources/Features/Projects/ChatFileScreen.swift` (новый) | экран файла: проект читается прежним маршрутом проекта, остальное — `/files/text`; Markdown рисуется `MarkdownDocumentRenderer`, заголовок `имя:строка` |
| `Sources/App/Navigation/AppRoute.swift` | маршрут `fileReader(path:chatID:line:)` |
| `Sources/App/Navigation/RouteDestinationView.swift` | маршрут → `ChatFileScreen` |
| `Sources/App/Navigation/RootShellView.swift` | обработчик `openURL`: `filepath:` кладёт маршрут файла |
| `Sources/Chat/Output/ChatStructuredOutputView.swift` | файл в материалах и блоке ссылки открывается тем же маршрутом |
| `Tests/ChatMaterialDestinationTests.swift` | три случая `filepath:` и отказы |
| `AGENT-WORK-SCOPES/2026-12.md` (новый) | строка `LOCK-CHAT-FILE-LINKS-20261201` |
| `ARCHITECTURE-v1.md` | §3.9 про ссылку на файл |

Проверки: `Tools/test_chat_material_destination.py` 6/6 PASS,
`Tools/test_chat_link_presentation.py` 28/28 PASS, `swiftc -parse` затронутых
файлов чисто, сторожи `chat-thin-client-guard.py`, `design-system-guard.py`,
`screen-heading-guard.py` чисто, `xcodegen generate` выполнен.

## Чего нет

- Сборка, симулятор, UI-тесты и установка на iPhone не запускались: нужен
  отдельный прямой порог владельца. Вид чипа и экрана принимает владелец.
- Номер строки показывается в заголовке экрана и в подписи чипа; прокрутки к
  строке внутри файла нет.
- Файл больше 512 КБ и двоичный показываются плашкой «только текст», как у
  файлов проекта.
