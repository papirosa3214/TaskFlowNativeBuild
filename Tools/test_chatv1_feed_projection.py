#!/usr/bin/env python3
"""Изоляция строки ленты v1: XCTest на macOS без Xcode и симулятора.

Что проверяется: настоящий `ChatV1FeedProjection` на реальном Observation.
Стенд собирает production-файлы, без копии алгоритма проекции:

  • `Packages/NewChatCore` — модуль как в приложении;
  • `Sources/Features/ChatV1/ChatV1FeedProjection.swift` — проверяемый хелпер;
  • `Sources/Features/ChatV1/ChatV1Feed.swift` — разбор строки;
  • `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` — сохранённая строка;
  • `Sources/Features/ChatV1/ChatV1MessageAuthor.swift` — автор вида;
  • `Sources/Features/ChatV1/ChatV1OlderPage.swift` — зависимость загрузчика;
  • `Sources/Core/Common/JSONValue.swift` — конфликт имён как в приложении;
  • `Sources/Core/Models/Attachment.swift` — существующая модель вложения;
  • `Sources/Core/Models/ChatQuestion.swift` — существующая модель вопроса;
  • `Sources/Features/ChatV1/ChatV1MessageAttachmentMetadata.swift` — метаданные строки;
  • `Sources/Features/ChatV1/ChatV1MessageQuestionMetadata.swift` — вопрос строки;
  • `Tests/ChatV1FeedProjectionTests.swift` — поведение Observation.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

`--root <каталог>` прогоняет тот же стенд против копии кода.
`--naive` подменяет тело `apply` прежним обновлением всего массива: так
получается настоящий RED (decoder на все строки, новые объекты, родитель
стреляет). Без флага — стабильная проекция, GREEN.

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--root', default=None, help='каталог копии репозитория')
parser.add_argument('--naive', action='store_true',
                    help='подменить apply прежним обновлением всего массива')
parser.add_argument('--filter', default=None,
                    help='имена тестов через запятую; без флага — весь файл')
args = parser.parse_args()

root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parents[1]

PACKAGE = 'Packages/NewChatCore/Sources/NewChatCore'
PROJECTION = 'Sources/Features/ChatV1/ChatV1FeedProjection.swift'
FEED = 'Sources/Features/ChatV1/ChatV1Feed.swift'
LOADING = 'Sources/Features/ChatV1/ChatV1HistoryLoading.swift'
AUTHOR = 'Sources/Features/ChatV1/ChatV1MessageAuthor.swift'
OLDER_PAGE = 'Sources/Features/ChatV1/ChatV1OlderPage.swift'
APP_JSON_VALUE = 'Sources/Core/Common/JSONValue.swift'
ATTACHMENT = 'Sources/Core/Models/Attachment.swift'
CHAT_QUESTION = 'Sources/Core/Models/ChatQuestion.swift'
SAVED_DETAILS = 'Sources/Features/ChatV1/ChatV1MessageSavedDetails.swift'
QUESTION_METADATA = 'Sources/Features/ChatV1/ChatV1MessageQuestionMetadata.swift'
ATTACHMENT_METADATA = 'Sources/Features/ChatV1/ChatV1MessageAttachmentMetadata.swift'
ATTACHMENTS_VIEW = 'Sources/Features/ChatV1/ChatV1MessageAttachmentsView.swift'
ATTACHMENT_PREVIEW = 'Sources/Features/ChatV1/ChatV1AttachmentPreview.swift'
TESTS = 'Tests/ChatV1FeedProjectionTests.swift'
# Правило быстрых вариантов ответа проверяется тем же стендом: оно теперь
# считается на снимок целиком (`repliesByMessage`), а не по строке.
POLICY_TESTS = 'Tests/ChatQuickReplyPolicyTests.swift'
SCREEN = 'Sources/Features/ChatV1/ChatV1ChatScreen.swift'
ROW = 'Sources/Features/ChatV1/ChatV1MessageRow.swift'

SOURCES = ['Sources/Features/ChatV1/T3DelegationPresentation.swift', 'Sources/Features/ChatV1/ChatV1ComposerMessage.swift', 'Sources/Features/ChatV1/ChatV1Outgoing.swift', 'Sources/Core/Models/ChatQuickReplyPolicy.swift', ATTACHMENT, CHAT_QUESTION, ATTACHMENT_METADATA, QUESTION_METADATA, PROJECTION, FEED, LOADING, AUTHOR, OLDER_PAGE, APP_JSON_VALUE, POLICY_TESTS, TESTS]

# Поля сохранённой строки разбирает `ChatV1MessageSavedDetails` моделями прежней
# комнаты (`RoleChatMessage` и то, что он тянет). Файлы ниже — те же
# production-файлы, без копий моделей в стенде.
SAVED_DETAILS_SOURCES = [
    'Sources/Core/Models/RoleChat.swift',
    'Sources/Core/Models/ChatExecutionMode.swift',
    'Sources/Core/Models/ChatMessageDeliveryState.swift',
    'Sources/Core/Models/ChatMessageInterruption.swift',
    'Sources/Core/Models/ChatServerBlock.swift',
    'Sources/Core/Models/AgentComponent.swift',
    'Sources/Chat/Feed/ChatRichContent.swift',
    'Sources/Core/Models/NoteDocument.swift',
    'Sources/Core/Common/ParsedValueCache.swift',
    'Sources/Core/Common/DateFormats.swift',
    'Sources/Core/Models/RoleChatStartAnew.swift',
    'Sources/Core/Common/CalendarDateMath.swift',
    'Sources/Core/Models/RoleSessionList.swift',
    'Sources/Core/Models/ChatComposerControls.swift',
    'Sources/Core/Models/ChatRooms.swift',
    'Sources/Core/Models/TaskCodeChanges.swift',
    SAVED_DETAILS,
]
SOURCES += SAVED_DETAILS_SOURCES
SOURCES += ['Sources/Core/Models/T3ExternalModels.swift', 'Sources/Features/ChatV1/T3ChatPresentation.swift']

NAIVE_APPLY = '''
        let decoded = decoding.messages(snapshot, chatID, roleMemberIDs)
        var authors: [String: ChatV1MessageAuthor] = [:]
        for row in snapshot where !row.isDraft {
            applyChecklist?(row.id, decoding.checklistState(row.payload))
            if let author = decoding.author(row.payload) {
                authors[row.id] = author
            }
        }
        rows = decoded.map { message in
            ChatV1FeedRowState(
                messageID: message.messageID,
                message: message,
                author: authors[message.messageID]
            )
        }
        isWorking = decoded.contains { $0.status == .streaming }
'''

STUB = r'''import Foundation

struct APIClient {
    struct Page {
        let data: Data
        let hasMore: Bool?
    }
    func roleChatMessagesPage(
        id: String,
        after: Int? = nil,
        before: Int? = nil,
        limit: Int? = nil
    ) async throws -> Page {
        Page(data: Data("{\"messages\":[]}".utf8), hasMore: nil)
    }
}

final class LocalStore {
    static let shared = LocalStore()
    static let v1MessageWindow = 200
    struct FeedRow: Equatable, Sendable {
        let id: String
        let sequence: Int
        let payload: Data
        let isDraft: Bool
    }
    func upsertMessages(chatID: String, payload: Data) throws {}
    func setSyncState(_ key: String, _ value: String) {}
}

enum SyncStateKeys {
    static let chatsPaging = "chats.paging"
}
// `ChecklistItemState` в стенде больше нет: его привозит
// `Sources/Core/Models/RoleChat.swift` — тот же файл, которым приложение
// разбирает сохранённую строку.
'''


def dev_frameworks() -> tuple[Path, Path]:
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    return frameworks, libraries


def run(command: list[str], what: str) -> int:
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        print(f'ОШИБКА: {what}')
        print(result.stderr[-8000:])
    return result.returncode


def patch_naive(source: str) -> str:
    pattern = re.compile(r'// BEGIN APPLY\n.*?// END APPLY', re.S)
    replacement = '// BEGIN APPLY\n' + NAIVE_APPLY.rstrip() + '\n        // END APPLY'
    patched, count = pattern.subn(replacement, source, count=1)
    if count != 1:
        raise SystemExit('ОШИБКА: в проекции нет ровно одного блока BEGIN/END APPLY')
    return patched


def static_checks(source_root: Path) -> list[str]:
    failures: list[str] = []

    def read(rel: str) -> str:
        path = source_root / rel
        if not path.exists():
            failures.append(f'нет файла: {rel}')
            return ''
        return path.read_text()

    projection = read(PROJECTION)
    screen = read(SCREEN)
    row = read(ROW)
    tests = read(TESTS)

    def check(condition: bool, message: str) -> None:
        if condition:
            print(f'  ✓ {message}')
        else:
            failures.append(message)
            print(f'  ✗ {message}')

    print('Статика проекции и экрана')
    check('@Observable' in projection and 'ChatV1FeedRowState' in projection,
          'устойчивые @Observable объекты строк')
    check('@ObservationIgnored' in projection and 'fingerprints' in projection,
          'отпечатки не Observation-зависимость')
    check('ChatV1Feed.messages' in projection, 'разбор — существующий ChatV1Feed')
    check('ChatV1HistoryLoading.checklistState' in projection,
          'чеклист — существующий HistoryLoading')
    check('ChatV1MessageAuthor.decode' in projection, 'автор — существующий хелпер')
    check('JSONDecoder' not in projection and 'JSONSerialization' not in projection,
          'своего JSON-парсера в проекции нет')
    check('messages = ChatV1Feed.messages' not in screen,
          'экран не переприсваивает весь массив сообщений')
    check('@State private var messages:' not in screen,
          'родительского массива messages рядом нет')
    check('messageAuthors' not in screen, 'словаря авторов на экране больше нет')
    viewport = read('Sources/Features/ChatV1/ChatV1FeedViewport.swift')
    check('rows: feedProjection.rows' in screen and 'ForEach(rows)' in viewport,
          'shared viewport iterates stable rows')
    check('ChatV1ProjectedMessageRow' in screen and 'ChatV1ProjectedMessageRow' in row,
          'row reads message/author internally')
    feed_body = screen.split('rowContent: { row in', 1)[-1].split('footer: {', 1)[0] + viewport
    check(not re.search(r'row\.message(?!ID)', feed_body),
          'родительский ForEach не читает row.message')
    check('feedProjection.isWorking' in screen, 'isWorking берётся из проекции')
    check('withObservationTracking' in tests, 'тест реального Observation')

    print('Вложения сохранённой строки (§4.6)')
    metadata = read(ATTACHMENT_METADATA)
    attachments_view = read(ATTACHMENTS_VIEW)
    preview = read(ATTACHMENT_PREVIEW)
    check('ApiChatAttachment' in metadata, 'метаданные читают существующую модель ApiChatAttachment')
    check('JSONDecoder' not in projection and 'JSONSerialization' not in metadata,
          'своего JSON-парсера во вложениях нет')
    check('Decodable' in metadata, 'поля читает типизированный Decodable-конверт')
    check('ChatV1MessageAttachmentMetadata.decode' in projection,
          'проекция читает вложения через метаданные вида')
    check('row.isDraft' in projection and 'attachments' in projection,
          'для черновика вложений нет')
    check('lhs.attachments == rhs.attachments' in row,
          'вложения входят в сравнение строки')
    check('ChatV1MessageAttachmentsView(attachments:' in row,
          'вложения рисуются в своём пузыре')
    check('ChatAttachmentImage' in attachments_view and 'ChatFileChip' in attachments_view,
          'фото и файлы — существующими компонентами')
    check('isVoiceRecording' in attachments_view,
          'голос не маскируется обычным файлом: отбор по isVoiceRecording')
    check('downloadAttachment(id:' in preview,
          'предпросмотр качает существующим downloadAttachment(id:)')
    check('lastPathComponent' in preview, 'безопасное имя временного файла')
    return failures


def main_source(test_filter: str | None) -> str:
    header = 'import Foundation\nimport XCTest\n'
    # `defaultTestSuite` отдаёт новый объект на каждый вызов — держим один и тот же.
    suites = 'let suites = [ChatV1FeedProjectionTests.defaultTestSuite, ChatQuickReplyPolicyTests.defaultTestSuite]'
    if not test_filter:
        return header + (
            f'{suites}\n'
            'for suite in suites { suite.run() }\n'
            'exit(suites.allSatisfy { $0.testRun?.hasSucceeded == true } ? 0 : 1)\n'
        )
    names = ', '.join(f'"{name.strip()}"' for name in test_filter.split(',') if name.strip())
    return header + f'''{suites}
let wanted = [{names}]
var matched = 0
var failed = false
for all in suites {{
    let suite = XCTestSuite(name: "Filtered")
    for test in all.tests where wanted.contains(where: {{ test.name.contains($0) }}) {{
        suite.addTest(test)
        matched += 1
    }}
    if suite.tests.isEmpty {{ continue }}
    suite.run()
    if suite.testRun?.hasSucceeded != true {{ failed = true }}
}}
if matched == 0 {{
    print("ОШИБКА: ни один тест не совпал с --filter")
    exit(2)
}}
exit(failed ? 1 : 0)
'''


def core_missing_protocol_source() -> str | None:
    """Регрессия чужого коммита: `JSONValueDecodable` пропал из модуля.

    Протокол объявлен в `SessionModels.swift`, который убрали в архив
    (`8aa18b11`), — модуль `NewChatCore` без него не собирается. Стенд не
    лечит репозиторий и не прячет поломку: он печатает предупреждение и
    добавляет объявление только в свою сборку модуля, чтобы проверка кода
    ленты не зависела от чужой незакрытой регрессии.
    """
    for path in (root / PACKAGE).glob('*.swift'):
        if 'protocol JSONValueDecodable' in path.read_text():
            return None
    print('ВНИМАНИЕ: в Packages/NewChatCore нет JSONValueDecodable — '
          'модуль не собирается без него (регрессия 8aa18b11). '
          'Стенд добавляет объявление только в свою сборку.')
    return 'public protocol JSONValueDecodable {\n    init?(json: JSONValue)\n}\n'


def compile_and_run(tmp: Path, projection_source: str) -> int:
    frameworks, libraries = dev_frameworks()
    package_sources = sorted(str(path) for path in (root / PACKAGE).glob('*.swift'))
    missing_protocol = core_missing_protocol_source()
    if missing_protocol:
        shim = tmp / 'core' / 'StandJSONValueDecodable.swift'
        shim.parent.mkdir(parents=True, exist_ok=True)
        shim.write_text(missing_protocol)
        package_sources.append(str(shim))
    module = tmp / 'NewChatCore.swiftmodule'
    library = tmp / 'libNewChatCore.dylib'
    code = run(['swiftc', '-emit-library', '-emit-module', '-module-name', 'NewChatCore',
                '-swift-version', '5', '-emit-module-path', str(module),
                '-o', str(library), *package_sources],
               'модуль NewChatCore не собрался')
    if code != 0:
        return 2

    for rel in SOURCES:
        text = (root / rel).read_text() if rel != PROJECTION else projection_source
        (tmp / Path(rel).name).write_text(text)
    (tmp / 'StandAPIClient.swift').write_text(STUB)
    (tmp / 'main.swift').write_text(main_source(args.filter))

    binary = tmp / 'tests'
    command = ['swiftc',
               '-I', str(tmp), '-L', str(tmp), '-lNewChatCore',
               '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
               '-Xlinker', '-rpath', '-Xlinker', str(tmp),
               '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
               '-Xlinker', '-rpath', '-Xlinker', str(libraries)]
    command += sorted(str(path) for path in tmp.glob('*.swift'))
    command += ['-o', str(binary)]
    if run(command, 'стенд не собрался') != 0:
        return 2
    return subprocess.run([str(binary)]).returncode


def main() -> int:
    missing = [path for path in SOURCES if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    projection = (root / PROJECTION).read_text()
    if args.naive:
        projection = patch_naive(projection)

    with tempfile.TemporaryDirectory(prefix='chatv1-feed-proj-') as tmp_dir:
        code = compile_and_run(Path(tmp_dir), projection)

    if args.naive:
        print('== RED — прежнее обновление всего массива'
              if code != 0 else '== ОШИБКА: naive apply не дал RED')
        return 0 if code != 0 else 1

    if code != 0:
        print('== RED — изоляция строки ленты')
        return code

    static_failures = static_checks(root)
    if static_failures:
        print('== RED — статика проекции')
        return 1
    print('== GREEN — изоляция строки ленты')
    return 0


if __name__ == '__main__':
    sys.exit(main())
