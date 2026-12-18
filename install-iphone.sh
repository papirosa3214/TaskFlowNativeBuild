#!/bin/bash
# ═══════════ Накатить TaskFlow на iPhone ═══════════
#
# Нужно примерно раз в неделю: бесплатная подпись Apple живёт 7 дней, после
# чего приложение перестаёт запускаться.
#
# Этот файл — дословно та последовательность, которой владелец ставит задачник
# руками (15.09.2026). Он же вызывается кнопкой «Задачник» в пульте .110:
# панель просит службу InfraPanelInstaller на Маке, та запускает этот скрипт.
# Служба не может выполнить произвольную команду — только то, что здесь.
#
# Рядом у ГеоФото лежит install-iphone.sh, который ищет телефон сам. Здесь
# устройство названо явно, как в команде владельца; если понадобится ставить
# на другой телефон — менять эту одну строку.

set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd -P)"
SOURCE_ONLY=0
case "${1:-}" in
  "") ;;
  --source-only) SOURCE_ONLY=1 ;;
  *) echo "Использование: $0 [--source-only]" >&2; exit 2 ;;
esac
[ "$#" -le 1 ] || { echo "Лишние аргументы." >&2; exit 2; }

# Запуск только из основной копии; состояние её ветки и файлы не меняем.
if [ "$(git rev-parse --show-toplevel)" != "$ROOT" ] ||
   [ "$(git rev-parse --absolute-git-dir)" != "$(git rev-parse --path-format=absolute --git-common-dir)" ]; then
  echo "Установщик нужно запускать из основной папки TaskFlowNativeBuild, не из worktree." >&2
  exit 1
fi

# Включаем штатную обёртку xcodebuild и Homebrew также для запуска из пульта.
export PATH="$HOME/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

DEVICE_ID="00008150-001545400144401C"
GITHUB_URL="https://github.com/papirosa3214/TaskFlowNativeBuild.git"
GITHUB_REF="refs/taskflow/iphone-install/github-main"
BUILD_DIR="$ROOT/build_device"
RUN_DIR="$BUILD_DIR/.github-iphone-install"
SOURCE="$RUN_DIR/source"

# Конфигурация сборки — по умолчанию Release, то есть оптимизированная.
#
# Почему Release (владелец 29.10.2026): на телефоне стояла Debug-сборка, и
# TaskFlow ел 50–100% CPU — профиль iPhone показал 13 срабатываний за 11 дней,
# всегда во фронте. В Debug нет оптимизации Swift, а SwiftUI в Debug тяжелее
# в разы: даже разбор JSON (Foundation собран заранее и одинаков) стоит
# одинаково, а вот отрисовка и собственная логика — заметно дороже.
#
# Debug-сборка нужна только для отладки. Взять её можно так:
#   CONFIG=Debug ./install-iphone.sh
CONFIGURATION="${CONFIG:-Release}"
CHATGPT_PLAN_ORIGIN="${TASKFLOW_CHATGPT_PLAN_ORIGIN:-}"
BUZZ_OWNER_ORIGIN="${TASKFLOW_BUZZ_OWNER_ORIGIN:-}"
if [ -n "$BUZZ_OWNER_ORIGIN" ] && [[ ! "$BUZZ_OWNER_ORIGIN" =~ ^https://[a-z0-9.-]+\.ts\.net(:[0-9]{1,5})?$ ]]; then
  echo "Нужен защищённый адрес Buzz внутри Tailnet." >&2
  exit 2
fi

if [ -n "$CHATGPT_PLAN_ORIGIN" ] && [[ ! "$CHATGPT_PLAN_ORIGIN" =~ ^https://[a-z0-9.-]+\.ts\.net(:[0-9]{1,5})?$ ]]; then
  echo "Нужен защищённый адрес входа ChatGPT внутри Tailnet." >&2
  exit 2
fi


шаг() { printf '\n\033[1m▸ %s\033[0m\n' "$1"; }

# Приватная папка одновременно служит блокировкой. Стабильный путь
# исходников нужен для повторного использования инкрементального кэша Xcode.
mkdir -p "$BUILD_DIR"
if ! (umask 077; mkdir "$RUN_DIR"); then
  echo "Установка уже идёт или осталась её папка после аварийного прерывания: $RUN_DIR" >&2
  exit 1
fi
cleanup_source() {
  cd "$ROOT"
  rm -rf -- "$RUN_DIR"
}
trap cleanup_source EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$SOURCE"

шаг "Забираю свежий main с GitHub"
# Отдельный ref, не main, не origin/main и не общий FETCH_HEAD. Без сети
# установка останавливается; ни локальная ветка, ни старый .app не подставляются.
if ! git fetch --no-tags --no-recurse-submodules --no-write-fetch-head   "$GITHUB_URL" "+refs/heads/main:$GITHUB_REF"; then
  echo "Не удалось получить main с GitHub. Ничего не установлено." >&2
  exit 1
fi
SHA="$(git rev-parse --verify "$GITHUB_REF^{commit}")"
git archive --format=tar "$SHA" | tar -xf - -C "$SOURCE"
printf 'Источник сборки: GitHub main (%s)\n' "$SHA"

if [ "$SOURCE_ONLY" = "1" ]; then
  echo "Снимок готов и проверен; сборка и установка не запущены."
  exit 0
fi

# Уже идёт xcodebuild или тестовый раннер — не начинаем вторую сборку.
if pgrep -x xcodebuild >/dev/null || pgrep -f 'xctest|XCTRunner' >/dev/null; then
  printf '\033[31m✗ Уже идёт сборка или тесты — вторую не запускаю:\033[0m\n'
  pgrep -fl 'xcodebuild|xctest|XCTRunner' | grep -v xcodebuildmcp || true
  exit 1
fi

cd "$SOURCE"
шаг "Пересобираю проект из GitHub-снимка"
xcodegen generate --use-cache

BUILD_STARTED=$SECONDS

# Компиляция и подпись используют общий iOS destination; живое подключение
# к конкретному телефону нужно только devicectl после успешной сборки.
шаг "Собираю и подписываю ($CONFIGURATION)"
# `-allowProvisioningUpdates` — чтобы xcodebuild мог САМ перевыпустить профиль
# бесплатной подписи. Без флага, когда профиль истёк, сборка падает на
# «No profiles for 'com.maksim.taskflow.native' were found… Automatic signing is
# disabled and unable to generate a profile», хотя код собирается (проверено
# 22.09.2026 — владелец ловил именно это). В Xcode профиль обновляется молча,
# из командной строки для этого нужно разрешение явно; иначе пришлось бы каждый
# раз открывать Xcode руками.
#
# `-configuration Release` обязателен: без него xcodebuild берёт конфигурацию
# схемы, а в схеме TaskFlow стоит `run: config: Debug` — отсюда и тянулась
# неоптимизированная сборка.
#
# Вход с Apple ID в Xcode: без него xcodebuild не перевыпустит профиль
# бесплатной подписи, который живёт 7 дней. Xcode 27.3 после обновления
# (17.12.2026) остался без аккаунтов, а профиль TaskFlow истёк 19.12.2026
# в 00:39 — сборка упала на «No Accounts: Add a new account in Accounts
# settings» и «No profiles for 'com.maksim.taskflow.native' were found».
# Предупреждаем до сборки; если сборка всё же упала на этой ошибке —
# ниже печатаем точные шаги входа и где лежит полный лог сборки.
xcode_account_state() {
  python3 - "$HOME/Library/Preferences/com.apple.dt.Xcode.plist" <<'ACCOUNT_PY' 2>/dev/null || echo unknown
import plistlib
import sys

try:
    data = plistlib.load(open(sys.argv[1], "rb"))
except Exception:
    print("unknown")
    sys.exit(0)

lists = data.get("DVTDeveloperAccountManagerAppleIDLists") or {}
teams = data.get("IDEProvisioningTeamByIdentifier") or {}
print("ok" if (any(lists.values()) or teams) else "none")
ACCOUNT_PY
}

шаг "Проверяю вход в Xcode (Apple ID)"
if [ "$(xcode_account_state)" = "none" ]; then
  printf '\033[33m! В Xcode нет входа с Apple ID: пока профиль подписи ещё\n'
  printf '  действителен, сборка пройдёт; когда истечёт (7 дней) — не подпишется.\033[0m\n'
fi

BUILD_LOG="$BUILD_DIR/xcodebuild-last.log"
if ! xcodebuild \
  -project TaskFlow.xcodeproj \
  -scheme TaskFlow \
  -configuration "$CONFIGURATION" \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$BUILD_DIR" \
  -jobs 4 \
  -allowProvisioningUpdates \
  "TASKFLOW_CHATGPT_PLAN_ORIGIN=$CHATGPT_PLAN_ORIGIN" \
  "TASKFLOW_BUZZ_OWNER_ORIGIN=$BUZZ_OWNER_ORIGIN" \
  build 2>&1 | tee "$BUILD_LOG"; then
  printf '\n\033[31m✗ Сборка не прошла.\033[0m\n'
  if grep -qE 'No Accounts|No profiles for' "$BUILD_LOG"; then
    printf 'Xcode не может выпустить профиль подписи без входа с Apple ID:\n'
    printf '  1. Открой Xcode → Settings (⌘,) → Accounts → «+» → Apple ID.\n'
    printf '  2. Войди под inet2938@mail.ru (пароль и код с iPhone).\n'
    printf '  3. Повтори ./install-iphone.sh — профиль перевыпустится сам\n'
    printf '     (в сборке уже есть -allowProvisioningUpdates).\n'
  else
    printf 'Подробности — в %s\n' "$BUILD_LOG"
  fi
  exit 1
fi
printf '\n▸ Сборка: %s с (команда: xcodebuild -configuration %s -derivedDataPath build_device -jobs 4 build)\n' \
  "$((SECONDS - BUILD_STARTED))" "$CONFIGURATION"

APP="$BUILD_DIR/Build/Products/$CONFIGURATION-iphoneos/TaskFlow.app"
if [ ! -d "$APP" ]; then
  printf '\n\033[31m✗ Сборка не найдена: %s\033[0m\n' "$APP"
  exit 1
fi

шаг "Ставлю на телефон"
if xcrun devicectl device install app --device "$DEVICE_ID" "$APP"; then
  :
else
  INSTALL_STATUS=$?
  printf '\nСборка готова (GitHub %s), но установка на iPhone не удалась.\n' "$SHA"
  printf 'Когда телефон доступен, повтори только установку, без сборки:\n'
  printf 'xcrun devicectl device install app --device %q %q\n' "$DEVICE_ID" "$APP"
  exit "$INSTALL_STATUS"
fi

шаг "Запускаю на телефоне"
# Телефон должен быть разблокирован и доверен: иначе запуск падает
# «FBSOpenApplicationErrorDomain error 7» (устройство Locked).
if xcrun devicectl device process launch --device "$DEVICE_ID" com.maksim.taskflow.native; then
  printf '\n\033[32m✓ Готово — задачник на телефоне и запущен.\033[0m\n'
else
  printf '\n\033[33m! Установлено, но не запустилось: разблокируй телефон и открой «Задачник» руками.\033[0m\n'
fi
printf 'Следующий раз понадобится примерно через неделю.\n'
