# Пилюля прежнего композера на экране v1 (17.11.2026)

Поле `ChatVoiceComposer` на новом экране уже стояло. Над ним не было того, что у прежней комнаты делает низ чата композером: пилюли плана и состояния, остановки хода, кружка «вниз», навыков и подсказок `/`.

Сделано тем же видом, без второй панели:

- `ChatWorkPlanStrip` и `ChatComposerPill` — план, отложенные, «Работает», «Стоп», «вниз».
- «Стоп» — прежний `api.stopRoleChat`. Отложенное (`queued`) не кладётся в ленту, статус пилюли перечитывается.
- События `chat.composer_status` (только этот чат) и `chat:work_plan` разбирает `ChatV1ComposerPolicy.chromeSignal`.
- Панель — `chatComposerBar`, затухание края выключено, как в комнате.
- «Навыки и инструменты» и подсказки `/` — прежние `ChatCommandPicker` и `ChatSlashSuggestions`.

Не сделано в этом шаге: ответ на сообщение, быстрые ответы, оптимистичная вставка своей строки.

Проверка: `python3 Tools/test_chatv1_composer.py` — RED 21 тест, 3 падения на заглушке (`nil` / `false`), затем GREEN 21/21. `swiftc -parse` чисто, сторож дизайн-системы чисто, `git diff --check` чисто. Инкрементальная сборка `~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO -jobs 2 build` — BUILD SUCCEEDED, 68 с, без `clean`. Симулятор не запускался. Установка по слову владельца: `./install-iphone.sh`, Release, `build_device`, `-jobs 2`, без `clean`. Сборка 120 с, `BUILD SUCCEEDED`. Приложение `f5d0a7d2` поставлено и запущено.
