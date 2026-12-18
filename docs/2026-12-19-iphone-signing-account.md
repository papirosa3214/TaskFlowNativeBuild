# Установка на iPhone 19.12.2026: Xcode без входа Apple ID и истёкший профиль

## Что случилось

Сборка владельца (`install-iphone.sh`, Release для устройства) упала:

```
error: No Accounts: Add a new account in Accounts settings. (in target 'TaskFlow')
error: No profiles for 'com.maksim.taskflow.native' were found
error: No Accounts ... (TaskFlowWidgets, TaskFlowBroadcast)
```

## Причина (проверено на Маке, без сборки)

- Бесплатный профиль подписи TaskFlow (UUID `301c80f7-…`, создан
  11.12.2026 21:39 UTC) был действителен до **18.12.2026 21:39:15 UTC =
  19.12.2026 00:39:15 MSK** — это видно по `embedded.mobileprovision` в
  последнем собранном `.app`.
- В Xcode сейчас **нет ни одного входа с Apple ID**: в
  `~/Library/Preferences/com.apple.dt.Xcode.plist`
  `DVTDeveloperAccountManagerAppleIDLists.IDE.Identifiers.Prod = []`,
  `IDEProvisioningTeamByIdentifier = {}`. Xcode обновлён до 27.3 (27C47)
  17.12.2026; после обновления вход в аккаунт не восстанавливался
  (`Capabilities` заканчиваются файлом `capabilities-27.2-…`).
- Без аккаунта `xcodebuild -allowProvisioningUpdates` не может выпустить
  новый профиль на замену истёкшему — отсюда обе ошибки. Просроченный
  профиль TaskFlow при этом уже удалён из `Provisioning Profiles`.
- Сертификат `Apple Development: inet2938@mail.ru (83Y92HGXXS)` команды
  `RUD4WAP9DF` в связке ключей на месте и действителен до 12.08.2027.
  На диске остался только чужой профиль `com.maksim.geophotomarks`
  (до 20.12 01:18) — для TaskFlow он не подходит.
- В репозитории подпись настроена верно: `project.yml` —
  `DEVELOPMENT_TEAM: RUD4WAP9DF`, `CODE_SIGN_STYLE: Automatic`;
  `install-iphone.sh` уже передаёт `-allowProvisioningUpdates`.

## Что изменено

`install-iphone.sh` (после `xcodegen`, до `xcodebuild`):

- проверяет вход в Xcode (`xcode_account_state` по
  `com.apple.dt.Xcode.plist`) и предупреждает, если аккаунтов нет;
- вывод сборки пишется в `build_device/xcodebuild-last.log`;
- при ошибке сборки с «No Accounts» / «No profiles for» печатает точные
  шаги входа в Xcode и где лежит лог.

Сборка, симулятор и установка на iPhone не запускались.

## Что сделать владельцу

1. Xcode → Settings (⌘,) → Accounts → «+» → Apple ID →
   `inet2938@mail.ru`, пароль и код с iPhone.
2. Повторить `./install-iphone.sh` — профиль перевыпустится сам
   (`-allowProvisioningUpdates`), действует 7 дней.
