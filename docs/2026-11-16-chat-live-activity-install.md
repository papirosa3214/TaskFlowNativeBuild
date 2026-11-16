# Установка TaskFlow на iPhone — 16.11.2026

По прямому поручению владельца выполнен `./install-iphone.sh` из канонического рабочего дерева.

Первая сборка воспроизвела две ошибки `extra argument in call` в `ChatLiveActivityService.swift`: `Diag.log` принимает одну строку. Исправлены только эти два вызова: значения включены через интерполяцию. Поведение чатов не менялось.

Повторная инкрементальная сборка Release: `xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -configuration Release -destination id=00008150-001545400144401C -derivedDataPath build_device -jobs 2 -allowProvisioningUpdates build`. BUILD SUCCEEDED, 127 секунд. Дизайн-сторож и diff-check прошли. Симулятор и UI-тесты не запускались.

`devicectl` подтвердил установку `com.maksim.taskflow.native` на iPhone Air и успешный запуск. Активных xcodebuild/xctest/XCTRunner после завершения нет; MCP-серверы не являются сборками.

В сборку вошёл main `d6fb9984`, исправление диагностических вызовов и существующие незакоммиченные изменения рабочего дерева, о которых владелец уведомлён перед сборкой. Чужие изменения не коммитились. Live Activity на реальном экране оценивает владелец.

Логи: `/tmp/taskflow-iphone-install-20261116.log`, `/tmp/taskflow-iphone-install-20261116-retry.log`.
