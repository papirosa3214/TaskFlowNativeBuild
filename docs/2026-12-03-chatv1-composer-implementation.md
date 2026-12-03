# Композер Chat V1: что сделано по плану 03.12.2026

Продолжение `docs/2026-12-03-chatv1-composer-menu-design.md` и плана
`docs/superpowers/plans/2026-12-03-chatv1-composer-menu.md`. Задачи 1–2 были
закрыты раньше; здесь — Task 3 (композер) и Task 4 (иконки) и сдача.

## Task 3 — кнопки композера и контекст

- `Sources/Chat/Composer/ChatComposerRoleControls.swift` — новый вид включается
  явным параметром `ChatComposerV1Controls`; второго композера нет.
  - `ChatComposerPlusKnob`: «+» с кольцом замера. Тап — «Фото / Файл / Камера»
    (тот же `onAttachmentSource`), удержание 0,45 с — шторка контекста.
    Удержание не запускает тап: жест свой, не `Menu`.
  - `ChatComposerContextRing`: серая дорожка + белая дуга по доле. Доли нет —
    кольцо нейтральное, выдуманного нуля нет.
  - `ChatComposerMicKnob`: тап — прежняя диктовка в черновик; удержание в личном
    чате Помощника и при скрытой клавиатуре — выбор «диктовка / живой звонок» с
    протяжкой вверх. Решение принимает `ChatComposerGesture`, вид только рисует;
    запись не стартует до выбора.
- `Sources/Chat/Composer/ChatComposerGesture.swift` — перенесён из
  `Features/ChatV1` по реестру работ; добавлен `ChatComposerPressGesture`
  (порог удержания «+» и взаимоисключение тапа и удержания).
- `Sources/Features/ChatV1/ChatV1ContextPanel.swift` — шторка контекста
  (`ChatV1ContextSheet`) и её состояние (`ChatV1ThreadContextStore`): замер
  только из `GET /api/chats/:id/thread-resources`, состав — из прежнего снимка,
  операции — существующие `compactRoleChatSession` и `newRoleChatSession`,
  повтор тапа не запускает вторую операцию.
- `Sources/Features/ChatV1/ChatV1ChatScreen.swift` — передаёт `v1Controls`
  (доля из серверного снимка), владеет шторкой, убирает верхнюю кнопку звонка
  (звонок теперь с микрофона, условие прежнее), зазор пилюли и ввода −1 pt.
- `Sources/Features/ChatV1/ChatV1ComposerSession.swift` — хранит
  `ChatV1ThreadContextStore` рядом с прежними моделью и папкой.
- `Sources/Chat/Composer/ChatVoiceComposer.swift` — третий вход не появился:
  прежние ветки остались, новый вид включается параметром.

## Task 4 — иконки

- `Resources/Assets.xcassets/Lucide-*` — 20 официальных SVG Lucide v1.86.0
  (plus, mic, phone, square-pen, pin, pin-off, pencil, copy, archive, bot,
  users, folder, paperclip, git-fork, image, camera, file, minimize-2,
  rotate-ccw, chevron-left), шаблонная окраска.
- `Resources/Icons/Lucide/LICENSE` и `source.json` — ISC, версия, адрес
  источника, список файлов и единственное изменение (`currentColor` → `#000000`,
  геометрия путей не менялась).
- `Sources/DesignSystem/Components/TFActionIcon.swift` — единый вход для
  универсальных иконок; SF Symbols остаются у системных контролов.

## Чем проверено

- `python3 Tools/test_chat_composer_gesture.py` — 10/10 (тап, удержание,
  протяжка, отмена, клавиатура, взаимоисключение тапа и удержания «+»).
- `swiftc -parse` по всем изменённым Swift-файлам — чисто.
- `python3 Tools/design-system-guard.py --paths …` — «чисто».
- Сборка, симулятор, установка и проверка на телефоне **не запускались**: по
  плану это отдельное поручение владельца.

## Что осталось

- Переименование и «Скопировать ID» в троеточии: каркас (`ChatV1RenameSheet`,
  правка `ChatV1ThreadMenu`) лежит незакоммиченным от прошлого исполнителя; в
  этот коммит не вошёл.
- Живая проверка на устройстве — после сборки по отдельному приказу.
