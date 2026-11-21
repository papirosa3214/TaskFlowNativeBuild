# REVIEW 21.11.2026 — описание действия на экране подтверждения панели

## Что
Владелец (чат, 21.11.2026): на экране «Действие панели» под сырой командой нужно человеческое описание, что делает команда. Правка: панель может передавать второй аргумент `TaskFlow.runCommand(command, label)`; экран подтверждения показывает `label` над командой.

## Файлы
- Sources/Chat/Output/PanelCommandBridge.swift — `PanelCommandRequest` + поле `label` (строка, обрезка пробелов, ≤300 байт, иначе nil); `validated` парсит `label` необязательно (старые панели без label работают как раньше); JS-мост `runCommand(command, label)` валидирует label и передаёт его в `tfCommand` postMessage; `PanelCommandConfirmation` рисует label вторичной строкой над командой.

## Проверено
- Логика потока: userActivation → валидация → pending → подтверждение → показ label. label отсутствует/пустой/длинный → nil → экран как раньше.
- Право: `allowed`-проверка в `receive` не менялась.

## Не проверено
- Сборка и UI-тест (PanelCommandUITests) не запускались — сборка и симулятор только по прямому поручению владельца.

## Проверки
- `xcrun swiftc -parse Sources/Chat/Output/PanelCommandBridge.swift` — чисто.
- Сборка, симулятор, UI-тесты не запускались — только по прямому поручению владельца.
