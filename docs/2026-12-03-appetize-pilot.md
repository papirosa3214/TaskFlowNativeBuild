# TaskFlow в Appetize: отдельный облачный пилот

Проверено 03.12.2026. Состояние: публичная механика подтверждена; запуск TaskFlow заблокирован сборкой, тестовым API и отсутствием разрешения на внешнюю загрузку. Этот пилот не является реализацией компактного звонка.

## Что выполнено

- Через Safari открыт официальный публичный `https://appetize.io/demo`, запущен облачный iPhone 15 Pro / iOS 18.2 с Wikipedia. Проверено изображение запущенного приложения, скриншот возвращён в разговор.
- Запущен официальный `https://samples.appetize.io/screenshot_automation/launch.html`. После очереди облачный SDK-пример получил изображения Explore и Places для iPhone 16 Pro / iOS 18, EN/FR; видны также изображения для iPhone 12. Скриншот страницы результатов возвращён в разговор. Автоматический сценарий полностью на все устройства не засчитывается: остановлен после подтверждения нужной механики.
- Обе созданные для проверки вкладки/сеансы закрыты; подписки, аккаунты, токены и приложения не создавались. Приватные файлы и пароли не передавались. Mac использовался только как браузер облачного устройства и для чтения исходников/артефактов, без локальной сборки и запуска TaskFlow.

## Артефакт и версия iOS

Нужен ZIP/TAR.GZ с Simulator `.app`, не `.ipa`. Appetize рекомендует arm64 Simulator. [Официальная инструкция](https://docs.appetize.io/platform/app-management/uploading-apps/ios).

Найден существующий `/Users/max/Проекты/TaskFlowNativeBuild/build_sim/Build/Products/Debug-iphonesimulator/TaskFlow.app`. Только прочитаны Info.plist и бинарник: платформа iPhoneSimulator, SDK 27.2, minimum iOS 18.0; бинарник от 30.11.2026 08:04 и не содержит `chat.voice.start`. Это устаревшая сборка для данного сценария; она не загружалась. Второй более старый Simulator `.app` есть в build_check.

Документированный список и публичный endpoint `https://appetize.io/available-devices` содержат iPhone 18 Pro с iOS 27.2, iPhone 16 Pro с 18.2/26.0/27.2. Для пилота TaskFlow предлагается `device: iphone18pro`, `osVersion: 27.2`; точная 27.2.1 из физического iPhone в каталоге не указана. [Устройства](https://docs.appetize.io/features/devices-and-os-versions), [публичный каталог](https://appetize.io/available-devices).

## Тарифы, API и приватность

Для публичного демо использован бесплатный доступ без учётной записи. Free по текущей таблице: 30 минут в месяц, 2 одновременных устройства, ограничение сеанса 3 минуты, API доступен. В таблице визуально проверены значки: у Free нет Protect apps behind login, Embed your apps и Reporting API; у Starter они есть. Starter показан от $59/месяц при годовой оплате. Это кандидат для будущего приватного пилота, а не купленный или выбранный владельцем тариф. [Текущая таблица](https://appetize.io/pricing).

App Identifier link по умолчанию требует участника организации; Build Identifier/publicKey link по умолчанию разрешает запуск любому обладателю ссылки. Нельзя считать неизвестную ссылку приватным доступом. Перед одобренной загрузкой проверить реальные run/networkProxy/networkIntercept/debugLog permissions в аккаунте и тарифе. [App permissions](https://docs.appetize.io/platform/app-management/app-permissions).

API-токены принадлежат организации и имеют роль доступа. Ни токен, ни учётная запись в рамках пилота не создавались. Для автоматизации потребуется одобренный токен существующей организации с достаточной ролью; секрет не включать в URL, отчёт или скриншот. [API Tokens](https://docs.appetize.io/account/api-tokens).

Декларация SOC2/ISO и EU Cloud не подтверждает конкретный retention или регион аккаунта. Договор/срок хранения приватной сборки и логов в текущем аккаунте не проверены. [Security & Privacy](https://appetize.io/security-privacy). Внешнюю загрузку TaskFlow разрешает только отдельное подтверждение Максима.

## Как получить свежий .app вне Mac Максима

GitHub CI проекта сейчас отключён; не включать его и не добавлять автоматический workflow в этой работе. Ниже заготовка для отдельно разрешённого одноразового облачного macOS-раннера, с checkout согласованного SHA. Образ ARM64 с Xcode 27 существует в официальном каталоге (`xcode-27`; доступность и стоимость конкретному аккаунту проверять до запуска). [Runner images](https://github.com/actions/runner-images).

1. В облачной машине взять утверждённый SHA TaskFlowNativeBuild и его Swift packages. Проверить `uname -m`, `xcodebuild -version` и наличие SDK; x86_64/device-архив не выдавать за arm64 Simulator.
2. Использовать XcodeGen из доверенного пакета, выполнить `xcodegen generate` по существующему project.yml. Не брать DerivedData с домашнего Mac.
3. Собрать только Simulator приложение, без тестового suite и подписи. Один сборочный процесс, jobs=2, лимит шага 3 минуты; превышение — BLOCKED_BUILD, не молча увеличивать таймаут.

```sh
xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$RUNNER_TEMP/taskflow-simulator" \
  -jobs 2 ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build
ditto -c -k --sequesterRsrc --keepParent \
  "$RUNNER_TEMP/taskflow-simulator/Build/Products/Debug-iphonesimulator/TaskFlow.app" \
  "$RUNNER_TEMP/TaskFlow-simulator.zip"
shasum -a 256 "$RUNNER_TEMP/TaskFlow-simulator.zip"
```

4. Сохранить private CI artifact с SHA исходников, Xcode/SDK, архитектурой и checksum. До загрузки в Appetize остановиться. Облачный runner и сборка ещё не запускались, их успешность не подтверждена.

## Сценарий TaskFlow без координат

Сначала — разрешённая приватная сборка и доступный из Appetize тестовый API с тестовой учёткой владельца и личным direct-чатом `u-secretary`. Реальные домашние данные не использовать. Учётка должна иметь owner-права в тестовой среде: кнопка звонка в v1 скрыта у остальных ролей.

1. `client.startSession({device: 'iphone18pro', osVersion: '27.2', language: 'ru'})`, затем `session.launchApp('com.maksim.taskflow.native')`.
2. Считать `session.getUI()`. Войти тестовой учёткой через реальные элементы формы. В исходнике логин и SecureField пока без устойчивых accessibility identifiers; у SecureField пустая label. Поэтому не придумывать селекторы и не угадывать координаты. Разрешить селекторы по реально возвращённой UI-иерархии; если однозначного доступа нет — BLOCKED_LOGIN_SELECTOR с кадром формы. Пароль не печатать в журнал.
3. Открыть тот же личный чат существующим deep link `taskflow://chat-activity?kind=room&id=<testChatID>` (RootShellView уже поддерживает этот маршрут). Авторизацию deep link не заменяет.
4. Найти и нажать строго `accessibilityIdentifier: 'chat.voice.start'`. После нажатия проверить `voice.minimize` — появление существующего экрана звонка. Это UI-критерий, не доказательство соединения или разговора.
5. Вернуть screenshot и структурированный статус, затем закончить тестовую сессию. При ошибке сохранять кадр до завершения.

Ядро шага 4–5 для уже запущенной и аутентифицированной тестовой сессии (подготовлено по текущему SDK, на TaskFlow НЕ выполнено):

```js
async function checkVoiceEntry(session) {
  const button = { attributes: { accessibilityIdentifier: 'chat.voice.start' } };
  const callScreen = { attributes: { accessibilityIdentifier: 'voice.minimize' } };
  let status = 'FAIL_UI';
  try {
    await session.findElement(button, { timeout: 10000 });
    await session.tap({ element: button }, { timeout: 10000 });
    await session.findElement(callScreen, { timeout: 10000 });
    status = 'PASS_UI_CALL_SCREEN';
  } finally {
    const screenshot = await session.screenshot('base64');
    // Вызывающий код сохраняет PNG и JSON, не пишет base64 в обычный лог.
    return { status, screenshot, audioCallVerified: false };
  }
}
```

[Селекторы и tap](https://docs.appetize.io/javascript-sdk/automation/touch-interactions), [команды и getUI](https://docs.appetize.io/javascript-sdk/automation/device-commands), [screenshot](https://docs.appetize.io/javascript-sdk/api-reference/session).

## Блокеры и честный итог

- `BLOCKED_BUILD`: текущий найденный .app старее кнопки; свежей облачной сборки нет.
- `BLOCKED_UPLOAD_APPROVAL`: приватная сборка не разрешена к загрузке. Покупки также не разрешены.
- `BLOCKED_TEST_API`: APIClient штатно использует `http://192.168.1.110:3001`; DEBUG-переменная TASKFLOW_TEST_API_URL принимает только http://127.0.0.1. Appetize не находится в домашней LAN. Launch args не являются ProcessInfo.environment, поэтому нельзя обещать смену API одной настройкой SDK. Публичный/изолированный тестовый endpoint и способ его конфигурирования ещё не согласованы. Домашний сервер, VPN, туннели и firewall не открывались.
- `BLOCKED_TEST_ACCOUNT`: тестовые реквизиты для отдельной доступной среды не предоставлены/не найдены в этой задаче.
- iOS audio output в текущей документации Appetize не поддерживается (указан только Android). Пилот подтверждает UI, а не живой звук, микрофон или блокировку реального телефона. [Audio](https://docs.appetize.io/features/audio).

Итог механики: PASS_PUBLIC_DEMO и полученные облачным примером screenshots. Итог TaskFlow: BLOCKED, тестовой авторизации и нажатия chat.voice.start в облачном TaskFlow ещё не было. Приёмка звонка под блокировкой остаётся отдельной физической проверкой iPhone.
