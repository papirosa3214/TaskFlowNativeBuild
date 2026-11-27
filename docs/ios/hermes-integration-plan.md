# План интеграции iOS-приложения TaskFlow на бэкэнд Hermes

**Назначение:** технический план для передачи разработчику. Описывает маппинг каждого направления iOS-клиента TaskFlow на API Hermes Agent (Web UI, порт `:9120`), шаги интеграции, риски и ограничения. Без изменения кода — только документация.

**Источники фактов:**
- iOS-клиент: `~/Проекты/TaskFlowNativeBuild/Sources/Core/Networking/APIClient.swift`, `spec/API.md`, `ARCHITECTURE.md`.
- Hermes: `~/.hermes/hermes-agent/hermes_cli/web_routers/*.py` (HTTP API Web UI), `~/.hermes/config.yaml` (gateway `:9120`, webapp `host: 0.0.0.0`).
- Память/KB: Mnemosyne (общий банк), RAGFlow на `.110`.

**Дата:** 2026-11-23. Статус: черновик для обсуждения.

---

## 0. Общие принципы

1. **Не «перенаправить URL».** iOS-клиент жёстко привязан к `http://192.168.1.110:3001` с префиксом `/api` и контрактом TaskFlow (Fastify). Hermes Web UI работает на `:9120` с другим набором путей и моделями данных. Интеграция = переписывание networking-слоя и domain-моделей, а не смена базового адреса.
2. **Auth различается.** TaskFlow: `Authorization: Bearer *** (JWT или api_token `tf_...`) из Keychain. Hermes: session cookies (password login) или bearer-токены из native OAuth flow (RFC 8252). Для iOS предпочтителен native OAuth flow (bearer access/refresh tokens) — он предназначен для native-клиентов.
3. **Realtime различается.** TaskFlow: WebSocket `/ws`. Hermes: `/api/ws`, `/api/events` (WebSocket), `/api/display/ws`. Нужна адаптация `RealtimeClient`.
4. **TaskFlow-специфика отсутствует в Hermes.** Задачи, проекты, роли, комментарии, уведомления, метки, вложения задач — это сущности TaskFlow-сервера/БД. В Hermes они не представлены. Варианты: сохранить TaskFlow-сервер как источник истины для этих сущностей, либо перенести в Hermes-плагин/БД (отдельный проект).
5. **Hermes-native функционал** (память, KB, крон, инструменты, файлы, модели, конфиг, профили, realtime) можно потреблять напрямую.
6. **Хостинг.** Hermes сейчас на маке (`:9120`, слушает `*`), доступен в LAN. Для iOS-клиента нужен доступный хост (LAN/VPN) и включённый мак, либо вынос Hermes на сервер (`.110` или другой).

---

## 1. Сводная таблица маппинга

| # | Направление iOS | Текущий бэкэнд (TaskFlow) | Целевой бэкэнд (Hermes) | Сложность | Примечание |
|---|-----------------|---------------------------|-------------------------|-----------|------------|
| 1 | Auth / сессия | JWT/api_token, Keychain | Native OAuth (RFC 8252) или password login | Средняя | Нужен новый auth flow |
| 2 | Задачи (Tasks) | `/api/tasks/*` | **Нет в Hermes** | Высокая | Сохранить TaskFlow-сервер или перенести в Hermes-плагин |
| 3 | Проекты (Projects) | `/api/projects/*` | **Нет в Hermes** | Высокая | То же |
| 4 | Роли и чат (Roles/Chat) | `/api/roles/*`, `/api/chat/*` | `/api/sessions`, `/api/chat/workspaces` | Высокая | Модели данных различаются |
| 5 | Комментарии | `/api/comments/*` | **Нет в Hermes** | Высокая | Сохранить TaskFlow или перенести |
| 6 | Вложения/файлы/аватары/аудио | `/api/attachments/*`, `/api/avatars/*`, raw bytes | `/api/files/*`, `/api/media/*`, `/api/audio/*` | Средняя | Формат загрузки (raw bytes) совпадает |
| 7 | Уведомления | `/api/notifications/*` | **Нет в Hermes** | Высокая | Сохранить TaskFlow или перенести |
| 8 | Метки (Tags) | `/api/tags/*` | **Нет в Hermes** | Средняя | Сохранить TaskFlow или перенести |
| 9 | Настройки/профиль | `/api/auth/profile`, `/api/settings/*` | `/api/config`, `/api/ui-preferences`, `/api/profiles/*`, `/api/auth/me` | Средняя | Частичное совпадение |
| 10 | Память (Memory) | Отсутствует | `/api/memory/*` | Низкая | Hermes-native, добавить экран |
| 11 | База знаний (KB) | Отсутствует | RAGFlow API (`.110`) + `/api/mcp/*` | Низкая | Hermes-native, добавить экран |
| 12 | Крон-задачи (Cron) | Отсутствует | `/api/cron/*` | Низкая | Hermes-native, добавить экран |
| 13 | Инструменты (Tools) | Отсутствует | `/api/tools/*` | Низкая | Hermes-native, добавить экран |
| 14 | Realtime/WebSocket | `/ws` | `/api/ws`, `/api/events` | Средняя | Адаптация `RealtimeClient` |
| 15 | Медиа/аудио/TTS/STT | Аудио-вложения | `/api/media/*`, `/api/audio/*` | Средняя | Частичное совпадение |
| 16 | Конфигурация/модели | Отсутствует | `/api/config/*`, `/api/model/*` | Низкая | Hermes-native, добавить экран |

---

## 2. Направления (детально)

### 2.1 Auth и сессия

**Текущее (TaskFlow):**
- `Authorization: Bearer *** (JWT или api_token `tf_...`) из Keychain.
- `X-TaskFlow-Client: ios-native`.
- На 401 — чистка токена и разлогинивание (`NotificationCenter` → `SessionStore`).
- Токен живёт 30 дней (JWT), не обновляется автоматически.

**Целевое (Hermes):**
- Native OAuth flow (RFC 8252): `GET /auth/native/authorize` → redirect → `POST /auth/native/token` → bearer access/refresh tokens.
- Альтернатива: `POST /auth/password-login` (JSON) → session cookies.
- Идентичность: `GET /api/auth/me` → `{ user_id, email, display_name, org_id, provider, expires_at }`.
- WS-апгрейды: `POST /api/auth/ws-ticket` → single-use ticket.

**Шаги:**
1. Реализовать native OAuth flow в iOS: открыть системный браузер на `/auth/native/authorize`, получить код на loopback-redirect, обменять на токены через `/auth/native/token`.
2. Хранить access/refresh tokens в Keychain (вместо одного JWT).
3. Реализовать refresh: `POST /auth/native/refresh` при истечении access token.
4. Адаптировать `APIClient.applyIdentity`: отправлять `Authorization: Bearer <access_token>` вместо TaskFlow JWT/api_token.
5. Убрать `X-TaskFlow-Client` или заменить на идентификатор Hermes-клиента.
6. На 401: попытка refresh; если неудача — разлогинивание и экран входа.
7. Для WebSocket: получать ticket через `/api/auth/ws-ticket` перед апгрейдом.

**Риски:**
- Native OAuth flow требует loopback-redirect (127.0.0.1) — на iOS это возможно через `ASWebAuthenticationSession`.
- Refresh token rotation — нужно корректно обрабатывать replay/revocation.
- Hermes auth_required=True — без валидной сессии все `/api/*` возвращают 401.

---

### 2.2 Задачи (Tasks) и подзадачи

**Текущее (TaskFlow):**
- `/api/tasks/*` — CRUD, статусы, даты, приоритеты, подзадачи, вложения.
- Пагинация отсутствует (все списки целиком).
- Даты: `created_at`/`updated_at` — SQLite UTC без суффикса; `due_date` — календарная дата; `start_time` — время суток.

**Эндпоинты (TaskFlow):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/tasks` | Список задач |
| GET | `/api/tasks/:id` | Задача по ID |
| POST | `/api/tasks` | Создание задачи |
| PUT | `/api/tasks/:id` | Обновление задачи |
| DELETE | `/api/tasks/:id` | Удаление задачи |
| GET | `/api/tasks/:id/subtasks` | Подзадачи |
| POST | `/api/tasks/:id/subtasks` | Создание подзадачи |

**Целевое (Hermes):**
- **Нет сущности «задача» в Hermes.** Hermes оперирует сессиями (`/api/sessions`), инструментами, кроном, файлами.
- Вариант A: сохранить TaskFlow-сервер как источник истины для задач, iOS ходит в оба бэкэнда (TaskFlow для задач, Hermes для остального).
- Вариант B: перенести модель задач в Hermes-плагин/БД (отдельный проект, вне scope этого плана).

**Шаги (Вариант A — минимальный риск):**
1. Оставить `APIClient.baseURL` для задач на `http://192.168.1.110:3001`.
2. Для остальных направлений (память, крон, инструменты, файлы) создать отдельный `HermesAPIClient` с baseURL `http://<host>:9120`.
3. Разделить доменные модели: `TaskFlowTask` (TaskFlow) и `HermesSession` (Hermes).
4. В UI: экран задач использует TaskFlow API; экраны памяти/крона/инструментов — Hermes API.

**Шаги (Вариант B — полный перенос):**
1. Спроектировать схему задач в Hermes (плагин или расширение БД).
2. Реализовать CRUD endpoints в Hermes (или MCP-инструменты).
3. Мигрировать данные из TaskFlow SQLite в Hermes.
4. Переписать domain-модели iOS под новую схему.

**Риски:**
- Вариант A: два бэкэнда, двойная auth, сложность синхронизации.
- Вариант B: большой объём работы, потеря совместимости с веб-версией TaskFlow.

**Критерии приёмки (Вариант A):**
- [ ] Экран задач работает с TaskFlow-сервером (`:3001`) без изменений.
- [ ] Экраны памяти/крона/инструментов работают с Hermes (`:9120`).
- [ ] Auth для обоих бэкэндов работает корректно.
- [ ] Нет регрессий в существующем функционале задач.

**Критерии приёмки (Вариант B):**
- [ ] Схема задач спроектирована и задокументирована.
- [ ] CRUD endpoints реализованы в Hermes.
- [ ] Данные мигрированы.
- [ ] iOS domain-модели переписаны и протестированы.

---

### 2.3 Проекты (Projects)

**Текущее (TaskFlow):** `/api/projects/*` — CRUD проектов, привязка задач.

**Целевое (Hermes):** Нет сущности «проект» в Hermes. Hermes имеет `/api/profiles/projects/tree` (дерево проектов профилей) — но это не то же самое.

**Эндпоинты (TaskFlow):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/projects` | Список проектов |
| GET | `/api/projects/:id` | Проект по ID |
| POST | `/api/projects` | Создание проекта |
| PUT | `/api/projects/:id` | Обновление проекта |
| DELETE | `/api/projects/:id` | Удаление проекта |

**Эндпоинты (Hermes, частичное):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/profiles/projects/tree` | Дерево проектов профилей (не TaskFlow-проекты) |

**Шаги:** Аналогично задачам — либо сохранить TaskFlow-сервер, либо перенести.

**Риски:** То же, что для задач.

**Критерии приёмки:** То же, что для задач.

---

### 2.4 Роли и чат (Roles/Chat)

**Текущее (TaskFlow):**
- `/api/roles/*` — CRUD ролей (инструкции, модель, включение).
- `/api/chat/*` — сообщения, пагинация (курсор `before`, `limit` ≤ 50).
- Realtime через `/ws`.

**Целевое (Hermes):**
- `/api/sessions` — CRUD сессий (чат-сессии агента).
- `/api/sessions/{id}/messages` — сообщения сессии.
- `/api/chat/workspaces` — рабочие пространства чата.
- `/api/chat/file-upload`, `/api/chat/image-upload` — загрузка файлов/изображений в чат.
- Realtime: `/api/ws`, `/api/events` (WebSocket).

**Шаги:**
1. Маппинг: TaskFlow «роль» → Hermes «сессия» или «профиль» (зависит от семантики).
2. Переписать `ChatViewModel`/`RoleChatListRow` под Hermes sessions.
3. Адаптировать пагинацию: Hermes sessions/messages могут иметь другой формат курсора.
4. Адаптировать `RealtimeClient`: подключиться к `/api/ws` или `/api/events` вместо `/ws`.
5. Загрузка файлов/изображений в чат: использовать `/api/chat/file-upload` и `/api/chat/image-upload`.

**Риски:**
- Семантика «роль» (инструкции, модель, включение) не совпадает с Hermes «сессия».
- Realtime-протокол Hermes может отличаться от TaskFlow `/ws` (нужно изучить формат сообщений).
- Потеря функциональности (например, role slot execution) при переходе на Hermes.

---

### 2.5 Комментарии

**Текущее (TaskFlow):** `/api/comments/*` — комментарии к задачам.

**Целевое (Hermes):** Нет сущности «комментарий» в Hermes. Hermes имеет `/api/sessions/{id}/messages` — но это сообщения чата, не комментарии к задачам.

**Эндпоинты (TaskFlow):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/comments` | Список комментариев |
| GET | `/api/comments/:id` | Комментарий по ID |
| POST | `/api/comments` | Создание комментария |
| PUT | `/api/comments/:id` | Обновление комментария |
| DELETE | `/api/comments/:id` | Удаление комментария |

**Шаги:** Сохранить TaskFlow-сервер для комментариев или перенести в Hermes (например, как messages сессии, привязанной к задаче).

**Риски:** Потеря связи комментарий-задача при переносе.

---

### 2.6 Вложения, файлы, аватары, аудио

**Текущее (TaskFlow):**
- Вложения задач/комментариев/чата: raw bytes, `Content-Type` = MIME, имя в `?name=`.
- Аватары: `/api/avatars/:name` (публичный, без auth).
- Аудио: raw bytes, `audio/*`.
- Лимит: 15 МБ на вложение задач, 25 МБ общий.

**Целевое (Hermes):**
- `/api/files` — CRUD файлов (list, read, download, upload, mkdir, stream, ticket).
- `/api/files/upload`, `/api/files/upload-stream` — загрузка.
- `/api/files/download` — скачивание.
- `/api/media`, `/api/media/proxy` — медиа.
- `/api/audio/*` — TTS, STT, voice-config, speak, transcribe.

**Шаги:**
1. Адаптировать `uploadRaw`/`downloadRaw` под Hermes `/api/files/upload` и `/api/files/download`.
2. Аватары: заменить `/api/avatars/:name` на Hermes `/api/files` или `/api/media/proxy`.
3. Аудио: использовать `/api/audio/transcribe` (STT) и `/api/audio/speak` (TTS) вместо TaskFlow аудио-вложений.
4. Проверить лимиты: Hermes bodyLimit может отличаться.

**Риски:**
- Формат путей Hermes (`/api/files/{path}`) отличается от TaskFlow (`/api/attachments/:id`).
- Нужно адаптировать кэширование (ResponseCache, файловый кэш).

---

### 2.7 Уведомления

**Текущее (TaskFlow):** `/api/notifications/*` — список, отметка прочитанным.

**Целевое (Hermes):** Нет сущности «уведомление» в Hermes. Hermes имеет `/api/messaging/*` (платформы, relay) — но это интеграции с мессенджерами, не in-app уведомления.

**Эндпоинты (TaskFlow):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/notifications` | Список уведомлений |
| PUT | `/api/notifications/:id/read` | Отметить прочитанным |
| DELETE | `/api/notifications/:id` | Удалить уведомление |

**Эндпоинты (Hermes, частичное):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/messaging/platforms` | Платформы мессенджеров |
| GET | `/api/messaging/relay` | Relay-интеграция |

**Шаги:** Сохранить TaskFlow-сервер для уведомлений или перенести (например, через Hermes messaging relay + push-уведомления iOS).

**Риски:** Потеря in-app уведомлений при переходе на Hermes.

---

### 2.8 Метки (Tags)

**Текущее (TaskFlow):** `/api/tags/*` — CRUD меток, привязка к задачам.

**Целевое (Hermes):** Нет сущности «метка» в Hermes.

**Эндпоинты (TaskFlow):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/tags` | Список меток |
| POST | `/api/tags` | Создание метки |
| PUT | `/api/tags/:id` | Обновление метки |
| DELETE | `/api/tags/:id` | Удаление метки |

**Шаги:** Сохранить TaskFlow-сервер или перенести (например, как теги в Hermes skills/config).

**Риски:** Низкие (метки — простая сущность).

---

### 2.9 Настройки и профиль

**Текущее (TaskFlow):**
- `PUT /api/auth/profile` — обновление профиля (name, avatar_color).
- `/api/settings/*` — настройки приложения.

**Целевое (Hermes):**
- `GET /api/auth/me` — профиль пользователя.
- `PUT /api/auth/profile` — нет в Hermes (есть `/api/profiles/{name}` — но это профили Hermes, не пользователя).
- `/api/config` — конфигурация (GET/PUT).
- `/api/ui-preferences` — UI-предпочтения (GET/PUT).
- `/api/model/*` — выбор модели (info, options, set).
- `/api/profiles` — список профилей Hermes.

**Шаги:**
1. Профиль пользователя: использовать `/api/auth/me` для чтения, для обновления — возможно, через `/api/profiles/{name}` (если применимо) или оставить TaskFlow.
2. Настройки приложения: маппинг TaskFlow settings → Hermes `/api/config` + `/api/ui-preferences`.
3. Выбор модели: использовать `/api/model/options` и `/api/model/set` вместо TaskFlow AIServerModelSetting.
4. Удалить TaskFlow-специфичные настройки (X-Ollama-Model → Hermes model selection).

**Риски:**
- Модель настроек Hermes отличается от TaskFlow.
- Нужно проверить, какие настройки Hermes поддерживает.

---

### 2.10 Память (Memory)

**Текущее (TaskFlow):** Отсутствует.

**Целевое (Hermes):**
- `/api/memory` — CRUD записей памяти.
- `/api/memory/provider` — провайдер памяти.
- `/api/memory/providers/{name}/config`, `/api/memory/providers/{name}/setup` — настройка провайдера.
- `/api/memory/reset` — сброс.

**Шаги:**
1. Добавить экран «Память» в iOS-приложение.
2. Реализовать CRUD через `/api/memory`.
3. Настройка провайдера: `/api/memory/provider` + `/api/memory/providers/{name}/config`.
4. Сброс: `/api/memory/reset`.

**Риски:**
- Низкие (Hermes-native, API стабилен).

---

### 2.11 База знаний (KB)

**Текущее (TaskFlow):** Отсутствует (есть свой KB на сервере, но не в iOS).

**Целевое (Hermes):**
- RAGFlow на `.110` (порт обычно 9380) — HTTP API для поиска/чтения документов.
- Hermes MCP: `/api/mcp/servers`, `/api/mcp/catalog` — управление MCP-серверами (включая KB).
- Hermes memory: `/api/memory` (Mnemosyne).

**Эндпоинты (Hermes):**

| Метод | Путь | Описание |
|-------|------|----------|
| GET | `/api/mcp/servers` | Список MCP-серверов |
| GET | `/api/mcp/catalog` | Каталог MCP |
| POST | `/api/mcp/catalog/install` | Установка MCP-сервера |
| GET | `/api/memory` | Память (Mnemosyne) |

**Шаги:**
1. Добавить экран «База знаний» в iOS.
2. Поиск: использовать RAGFlow API (`.110`) или Hermes MCP-инструменты.
3. Чтение документа: RAGFlow API или Hermes `/api/mcp/*`.
4. Добавление урока: через Hermes MCP (kb add_lesson).

**Риски:**
- RAGFlow API может требовать отдельной auth.
- MCP-инструменты Hermes вызываются через агента, не напрямую из iOS — нужен прокси или прямой вызов RAGFlow.

---

### 2.12 Крон-задачи (Cron)

**Текущее (TaskFlow):** Отсутствует.

**Целевое (Hermes):**
- `/api/cron/jobs` — CRUD задач.
- `/api/cron/jobs/{job_id}` — детали.
- `/api/cron/jobs/{job_id}/trigger`, `/pause`, `/resume`, `/cancel` — управление.
- `/api/cron/jobs/{job_id}/runs` — история запусков.
- `/api/cron/blueprints`, `/api/cron/blueprints/instantiate` — шаблоны.
- `/api/cron/delivery-targets` — цели доставки.
- `/api/cron/fire` — ручной запуск.

**Шаги:**
1. Добавить экран «Крон» в iOS.
2. Реализовать CRUD через `/api/cron/jobs`.
3. Управление: trigger/pause/resume/cancel.
4. История: `/api/cron/jobs/{id}/runs`.
5. Шаблоны: `/api/cron/blueprints`.

**Риски:**
- Низкие (Hermes-native).

---

### 2.13 Инструменты (Tools)

**Текущее (TaskFlow):** Отсутствует.

**Целевое (Hermes):**
- `/api/tools/toolsets` — список toolsets.
- `/api/tools/toolsets/{name}` — детали toolset.
- `/api/tools/toolsets/{name}/config`, `/env`, `/model`, `/models`, `/provider`, `/post-setup` — настройка.
- `/api/tools/terminal/*` — терминал (backends, backend selection).
- `/api/tools/computer-use/*` — computer use (permissions, status).

**Шаги:**
1. Добавить экран «Инструменты» в iOS.
2. Список toolsets: `/api/tools/toolsets`.
3. Настройка: config/env/model/provider.
4. Терминал: `/api/tools/terminal/*`.

**Риски:**
- Низкие (Hermes-native).

---

### 2.14 Realtime / WebSocket

**Текущее (TaskFlow):**
- WebSocket `/ws` (без `/api`).
- `RealtimeClient` — подключение, отправка/приём сообщений.
- Используется для чата (streaming) и уведомлений.

**Целевое (Hermes):**
- `/api/ws` — WebSocket (общий).
- `/api/events` — события (WebSocket, channel-based).
- `/api/display/ws` — display WebSocket.
- `/api/host-terminal` — host terminal (WebSocket).
- WS-ticket: `POST /api/auth/ws-ticket` → ticket для апгрейда.

**Шаги:**
1. Адаптировать `RealtimeClient` для подключения к `/api/ws` или `/api/events`.
2. Перед апгрейдом: получить ticket через `/api/auth/ws-ticket`.
3. Адаптировать формат сообщений (Hermes может использовать другой протокол).
4. Для чата: использовать `/api/sessions/{id}/messages` + WebSocket для streaming.
5. Для уведомлений: использовать `/api/events` (channel-based).

**Риски:**
- Формат сообщений Hermes WebSocket может отличаться от TaskFlow `/ws`.
- Нужно изучить протокол (JSON-RPC? SSE? Custom?).

---

### 2.15 Медиа / аудио / TTS / STT

**Текущее (TaskFlow):** Аудио-вложения (raw bytes, `audio/*`).

**Целевое (Hermes):**
- `/api/media`, `/api/media/proxy` — медиа.
- `/api/audio/transcribe`, `/api/audio/transcribe-stream` — STT.
- `/api/audio/speak`, `/api/audio/speak-stream` — TTS.
- `/api/audio/voice-config`, `/api/audio/voice-live/*` — голосовые настройки.
- `/api/audio/elevenlabs/voices` — голоса ElevenLabs.

**Шаги:**
1. Заменить TaskFlow аудио-вложения на Hermes STT/TTS.
2. Использовать `/api/audio/transcribe` для распознавания речи.
3. Использовать `/api/audio/speak` для синтеза речи.
4. Настройки голоса: `/api/audio/voice-config`.

**Риски:**
- Низкие (Hermes-native).

---

### 2.16 Конфигурация и модели

**Текущее (TaskFlow):** `AIServerModelSetting` — выбор серверной модели (заголовок `X-Ollama-Model`).

**Целевое (Hermes):**
- `/api/config` — конфигурация (GET/PUT).
- `/api/config/defaults`, `/api/config/raw`, `/api/config/schema` — детали.
- `/api/model/info`, `/api/model/options`, `/api/model/set` — модели.
- `/api/model/auxiliary`, `/api/model/moa`, `/api/model/recommended-default` — вспомогательные модели.

**Шаги:**
1. Заменить `AIServerModelSetting` на `/api/model/options` + `/api/model/set`.
2. Использовать `/api/config` для чтения/записи конфигурации.
3. Убрать заголовок `X-Ollama-Model`.

**Риски:**
- Низкие (Hermes-native).

---

## 3. Общие шаги интеграции

### 3.1 Конфигурация (baseURL, auth)

1. Создать `HermesAPIClient` (отдельно от TaskFlow `APIClient`) с baseURL `http://<host>:9120`.
2. Реализовать auth flow (native OAuth или password login).
3. Хранить токены в Keychain.
4. Добавить переключатель: TaskFlow-режим (старый сервер) vs Hermes-режим (новый).
5. В DEBUG: env `HERMES_TEST_API_URL` для переопределения baseURL (аналог `TASKFLOW_TEST_API_URL`).

### 3.2 Маппинг моделей

1. Создать отдельные domain-модели для Hermes (не смешивать с TaskFlow).
2. Использовать Codable для декодирования Hermes-ответов.
3. Обработка дат: Hermes использует ISO 8601 (проверить), TaskFlow — SQLite UTC.

### 3.3 Тестирование

1. Unit-тесты для `HermesAPIClient` (mock URLSession).
2. Интеграционные тесты с реальным Hermes-сервером (`.110` или мак).
3. UI-тесты для новых экранов (память, крон, инструменты, KB).

### 3.4 Порядок реализации (рекомендуемый)

1. **Фаза 1 (низкий риск):** Auth flow + Память + Крон + Инструменты + Конфигурация/модели (Hermes-native, не ломает существующее).
2. **Фаза 2 (средний риск):** Файлы/медиа/аудио + Realtime адаптация.
3. **Фаза 3 (высокий риск):** Роли/чат маппинг на Hermes sessions.
4. **Фаза 4 (решение по задачам):** Вариант A (сохранить TaskFlow-сервер) или Вариант B (перенос в Hermes-плагин).

---

## 4. Риски и ограничения

| Риск | Описание | Митигация |
|------|----------|-----------|
| Внутренний API Hermes | Endpoints Web UI не публичный контракт, могут меняться | Зафиксировать версию Hermes, мониторить changelog |
| Auth различается | TaskFlow JWT vs Hermes session/bearer | Реализовать оба flow, переключатель |
| TaskFlow-специфика | Задачи/проекты/роли/комментарии/уведомления/метки отсутствуют в Hermes | Сохранить TaskFlow-сервер (Вариант A) или перенести (Вариант B) |
| Realtime протокол | Hermes WebSocket может отличаться от TaskFlow `/ws` | Изучить протокол, адаптировать `RealtimeClient` |
| Хостинг | Hermes на маке, нужен доступный хост | LAN/VPN или вынос на сервер |
| Два бэкэнда | При Варианте A — двойная auth, сложность синхронизации | Чёткое разделение: TaskFlow для задач, Hermes для остального |
| Даты | TaskFlow SQLite UTC vs Hermes ISO 8601 | Адаптировать парсинг дат |

---

## 5. Что не переносится (TaskFlow-специфика)

Следующие сущности **отсутствуют в Hermes** и требуют либо сохранения TaskFlow-сервера, либо переноса в Hermes-плагин/БД:

- Задачи (Tasks) и подзадачи
- Проекты (Projects)
- Роли (Roles) как сущности с инструкциями/моделями
- Комментарии (Comments)
- Уведомления (Notifications)
- Метки (Tags)
- Вложения задач/комментариев (Attachments) — специфичные
- Аватарами и архивы надиктовки (TaskFlow-специфичные)

**Рекомендация:** начать с Варианта A (сохранить TaskFlow-сервер для этих сущностей), параллельно оценивать Вариант B (перенос) для будущих итераций.

---

## 6. Приложение: ключевые файлы

**iOS-клиент (TaskFlow):**
- `Sources/Core/Networking/APIClient.swift` — HTTP-клиент, baseURL, auth.
- `Sources/Core/Realtime/RealtimeClient.swift` — WebSocket-клиент.
- `Sources/Core/Store/TaskSyncCachePolicy.swift`, `EntitySyncPolicy.swift` — синхронизация.
- `spec/API.md` — контракт TaskFlow API (840 строк).
- `ARCHITECTURE.md` — архитектура приложения.

**Hermes:**
- `~/.hermes/hermes-agent/hermes_cli/web_routers/` — HTTP API (sessions, memory, tools, cron, files, config, models, mcp, messaging, profiles, status, health, media, audio, git, ops, learning, desktop-plugins, gateway, webhooks, analytics, chat_workspaces, chat_ws).
- `~/.hermes/hermes-agent/hermes_cli/dashboard_auth/routes.py` — auth (password login, native OAuth, ws-ticket).
- `~/.hermes/config.yaml` — gateway `:9120`, webapp `host: 0.0.0.0`.

---

**Конец документа.**
