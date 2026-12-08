#!/usr/bin/env python3
"""«Блоки + хвост»: ни один символ ответа не пропадает из-за отставшей разметки.

Поломка владельца 19.11.2026: живой ход в чате роли не дописывался до конца.
Разметку сервер присылает не чаще раза в 300 мс, а телефон рисовал только её —
хвост текста после последней разметки не видел никто. Решение: сервер считает
хвост (`text_tail`), телефон рисует готовые блоки и под ними хвост простым
текстом. Здесь проверяются обе половины моста на настоящих исходниках:

  • `ChatV1BlocksTail.drawing` (`Sources/Core/Models/ChatServerBlock.swift`) —
    чистая функция, решающая, что рисовать: текст, блоки или блоки с хвостом;
  • `MessageBlockV1` / `MessageBlockDeltaV1` (`Packages/NewChatCore`) —
    приём `text_tail` с провода;
  • `MessageReducerV1` и JSON черновика — хвост доходит от дельты до ленты.

Собирается `swiftc` из файлов проекта; симулятор, Xcode и UI-тесты не нужны.

Запуск: python3 Tools/test_chatv1_blocks_tail.py
"""
from __future__ import annotations

import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

PACKAGE = ROOT / "Packages/NewChatCore/Sources/NewChatCore"

APP_SOURCES = [
    ROOT / "Sources/Core/Common/JSONValue.swift",
    ROOT / "Sources/Core/Models/AgentComponent.swift",
    ROOT / "Sources/Core/Models/ChatServerBlock.swift",
]

MAIN = r'''
import Foundation
import NewChatCore

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if ok { print("  ок   " + message) } else { failures += 1; print("  СТОП " + message) }
}

// Разметка ровно того вида, какой кладёт сервер: документ TipTap.
let markup = Data(#"[{"type":"doc","chars":9,"doc":{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Привет"}]}]}}]"#.utf8)
guard let blocks = ChatV1ServerMarkup.blocks(markup, key: "tail-1") else {
    print("СТОП: разметка сервера не разобралась")
    exit(1)
}

// Ход: разметка «Привет», текст ушёл дальше на «, мир».
let streaming = "Привет, мир"
check(ChatV1BlocksTail.drawing(text: streaming, blocks: blocks, tail: ", мир", isStreaming: true) == .blocksWithTail(", мир"),
      "живой ход: блоки плюс хвост простым текстом")
check(ChatV1BlocksTail.drawing(text: "Привет", blocks: blocks, tail: "", isStreaming: true) == .blocks,
      "первая живая разметка с пустым хвостом рисуется сразу")
check(ChatV1BlocksTail.drawing(text: streaming, blocks: blocks, tail: nil, isStreaming: true) == .plain,
      "старый сервер без хвоста: текст, а не обрезанная разметка")
check(ChatV1BlocksTail.drawing(text: "Привет", blocks: blocks, tail: "", isStreaming: false) == .blocks,
      "готовый ответ: блоки покрывают текст целиком")
check(ChatV1BlocksTail.drawing(text: "Привет", blocks: blocks, tail: nil, isStreaming: false) == .blocks,
      "готовый ответ без хвоста: блоки")
check(ChatV1BlocksTail.drawing(text: streaming, blocks: nil, tail: ", мир", isStreaming: true) == .plain,
      "нет разметки: текст как есть")
check(ChatV1BlocksTail.drawing(text: streaming, blocks: [], tail: ", мир", isStreaming: false) == .plain,
      "пустая разметка: текст как есть")
check(ChatV1BlocksTail.drawing(text: streaming, blocks: blocks, tail: "другой хвост", isStreaming: true) == .blocks,
      "хвост не продолжает текст: не дублируем показанное")
check(ChatV1BlocksTail.drawing(text: streaming + "\n\n", blocks: blocks, tail: "\n\n", isStreaming: true) == .blocks,
      "хвост из одних пробелов не рисуем")
let structured = blocks + [.structuredJSONStreaming("{")]
let jsonTail = #""kind":"report""#
check(ChatV1BlocksTail.drawing(text: "Привет" + jsonTail, blocks: structured, tail: jsonTail, isStreaming: true) == .blocks,
      "до следующего кадра не выводим сырой JSON под карточкой")

// Приём хвоста с провода: блок и дельта. `JSONValue` пакета указывается
// явно: у приложения свой такой же тип (Sources/Core/Common).
let blockJSON = NewChatCore.JSONValue.object([
    "block_id": .string("b-1"),
    "type": .string("text"),
    "revision": .number(3),
    "status": .string("streaming"),
    "format": .string("markdown"),
    "content": .string(streaming),
    "text_blocks": .array([]),
    "text_tail": .string(", мир"),
])
guard let block = MessageBlockV1(json: blockJSON) else {
    print("СТОП: блок с хвостом не разобрался"); exit(1)
}
check(block.textTail == ", мир", "блок несёт text_tail")
check(block.with(textBlocks: nil, textTail: ", мир") == block, "блок с тем же хвостом не меняется")

let bareJSON = NewChatCore.JSONValue.object([
    "block_id": .string("b-1"),
    "type": .string("text"),
    "revision": .number(1),
    "status": .string("complete"),
    "format": .string("markdown"),
    "content": .string("Привет"),
])
guard let bare = MessageBlockV1(json: bareJSON) else {
    print("СТОП: блок без хвоста не разобрался"); exit(1)
}
check(bare.textTail == nil, "без поля хвоста блок остаётся без хвоста")

let deltaJSON = NewChatCore.JSONValue.object([
    "block_id": .string("b-1"),
    "revision": .number(4),
    "append_text": .string(", мир"),
    "text_tail": .string(", мир"),
])
guard let delta = MessageBlockDeltaV1(json: deltaJSON) else {
    print("СТОП: дельта с хвостом не разобралась"); exit(1)
}
check(delta.textTail == ", мир", "дельта несёт text_tail")

let bareDelta = MessageBlockDeltaV1(json: NewChatCore.JSONValue.object([
    "block_id": .string("b-1"),
    "revision": .number(5),
    "append_text": .string("!"),
]))
check(bareDelta?.textTail == nil, "дельта без поля хвоста — как раньше")

// Хвост из дельты доходит до блока: иначе телефон снова показал бы обрезанный текст.
let startJSON = NewChatCore.JSONValue.object([
    "schema_version": .number(1),
    "conversation_id": .string("c-1"),
    "message_id": .string("m-1"),
    "revision": .number(2),
    "event_seq": .number(2),
    "status": .string("streaming"),
    "role": .string("assistant"),
    "origin": .object(["kind": .string("assistant"), "run_id": .string("r-1"), "input_message_id": .string("q-1")]),
    "blocks": .array([.object([
        "block_id": .string("b-1"),
        "type": .string("text"),
        "revision": .number(1),
        "status": .string("streaming"),
        "format": .string("markdown"),
        "content": .string("Привет"),
    ])]),
])
guard let startMessage = ChatMessageV1(json: startJSON) else {
    print("СТОП: сообщение не разобралось"); exit(1)
}
let deltaEvent = MessageEventV1(
    eventID: "e-3",
    conversationID: "c-1",
    messageID: "m-1",
    seq: 3,
    messageRevision: 3,
    type: .blockDelta,
    payload: .blockDelta(MessageBlockDeltaV1(
        blockID: "b-1",
        revision: 2,
        appendText: ", мир",
        textBlocks: nil,
        textTail: ", мир"
    ))
)
var state = MessageStateV1(snapshot: startMessage)
let effects = MessageReducerV1.reduce(&state, event: deltaEvent)
check(effects.isEmpty, "дельта применяется без восстановления снимком")
let applied = state.message?.blocks.first
check(applied?.content == "Привет, мир", "текст блока накоплен целиком")
check(applied?.textTail == ", мир", "хвост из дельты сохранён в блоке")
let validMarkup = try NewChatCore.JSONValue.parse(markup)

let formattedJSON = NewChatCore.JSONValue.object([
    "block_id": .string("b-1"),
    "revision": .number(3),
    "append_text": .string(""),
    "text_blocks": validMarkup,
    "text_tail": .string(""),
])
guard let formattedOnly = MessageBlockDeltaV1(json: formattedJSON) else {
    print("СТОП: кадр с одной разметкой не разобрался"); exit(1)
}
let formattedEvent = MessageEventV1(
    eventID: "e-4", conversationID: "c-1", messageID: "m-1",
    seq: 4, messageRevision: 4, type: .blockDelta,
    payload: .blockDelta(formattedOnly)
)
let formattingEffects = MessageReducerV1.reduce(&state, event: formattedEvent)
let refreshed = state.message?.blocks.first
check(formattingEffects.isEmpty && refreshed?.textTail == "" && refreshed?.content == "Привет, мир",
      "кадр с одной разметкой закрывает хвост, не печатая текст повторно")

// ChatV1LiveStore writes message.jsonData; the feed reads those bytes with
// JSONValue.parse and ChatMessageV1(json:), not the in-memory reducer state.
func restoredBlock(_ message: ChatMessageV1?) -> MessageBlockV1? {
    guard let message else { return nil }
    return (try? NewChatCore.JSONValue.parse(message.jsonData))
        .flatMap { ChatMessageV1(json: $0) }?.blocks.first
}

let restored = restoredBlock(state.message)
check(restored?.textTail == "", "БД черновика сохраняет явный пустой хвост")
let restoredMarkup = ChatV1ServerMarkup.blocks(restored?.textBlocks?.encoded(), key: "persisted-live")
check(ChatV1BlocksTail.drawing(text: restored?.content ?? "", blocks: restoredMarkup,
                              tail: restored?.textTail, isStreaming: true) == .blocks,
      "лента после чтения черновика показывает разметку до завершения сообщения")

let growsAgain = MessageEventV1(
    eventID: "e-5", conversationID: "c-1", messageID: "m-1",
    seq: 5, messageRevision: 5, type: .blockDelta,
    payload: .blockDelta(MessageBlockDeltaV1(
        blockID: "b-1", revision: 4, appendText: "!", textBlocks: nil, textTail: "!"
    ))
)
_ = MessageReducerV1.reduce(&state, event: growsAgain)
let next = restoredBlock(state.message)
let nextMarkup = ChatV1ServerMarkup.blocks(next?.textBlocks?.encoded(), key: "persisted-growing")
check(next?.textTail == "!" && ChatV1BlocksTail.drawing(
    text: next?.content ?? "", blocks: nextMarkup, tail: next?.textTail, isStreaming: true
) == .blocksWithTail("!"), "БД черновика сохраняет непустой хвост, его не теряет лента")
check(restoredBlock(startMessage)?.textTail == nil,
      "старый черновик без поля не превращается в подтверждение полной разметки")

if failures > 0 {
    print("СТОП: блоки и хвост в ChatV1 — \(failures) проверок не прошло")
    exit(1)
}
print("Блоки и хвост в ChatV1: все проверки пройдены.")
'''


def main() -> int:
    missing = [str(path) for path in APP_SOURCES if not path.exists()]
    if missing:
        print("ОШИБКА: нет файлов для стенда: " + ", ".join(missing))
        return 2
    with tempfile.TemporaryDirectory(prefix="chatv1-blocks-tail-") as directory:
        tmp = Path(directory)
        main_file = tmp / "main.swift"
        main_file.write_text(MAIN)

        # Пакет собирается отдельным модулем: в нём свой `JSONValue`, и в одном
        # модуле с приложением он столкнулся бы с `Sources/Core/Common`.
        module = tmp / "NewChatCore.swiftmodule"
        library = tmp / "libNewChatCore.dylib"
        package = subprocess.run(
            [
                "swiftc", "-emit-library", "-emit-module", "-module-name", "NewChatCore",
                "-swift-version", "5", "-emit-module-path", str(module),
                "-o", str(library),
                *[str(path) for path in sorted(PACKAGE.glob("*.swift"))],
            ],
            capture_output=True,
            text=True,
        )
        if package.returncode != 0:
            print("ОШИБКА: модуль NewChatCore не собрался")
            print(package.stderr[-4000:])
            return 2

        binary = tmp / "stand"
        command = [
            "swiftc",
            "-I", str(tmp), "-L", str(tmp), "-lNewChatCore",
            "-Xlinker", "-rpath", "-Xlinker", str(tmp),
            "-o", str(binary),
            *[str(path) for path in APP_SOURCES],
            str(main_file),
        ]
        built = subprocess.run(command, capture_output=True, text=True)
        if built.returncode != 0:
            print("ОШИБКА: стенд не собрался")
            print(built.stderr[:4000])
            return 2
        run = subprocess.run([str(binary)], capture_output=True, text=True)
        print(run.stdout, end="")
        if run.returncode != 0:
            print(run.stderr[:4000], end="")
        return run.returncode


if __name__ == "__main__":
    raise SystemExit(main())
