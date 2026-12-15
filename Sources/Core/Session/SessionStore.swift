import Foundation
import LocalAuthentication
import Observation

/// Сессия пользователя — вход/выход, автоподхват при запуске.
///
/// spec/API.md §2.2: JWT живёт 30 дней и дальше не обновляется автоматически;
/// LAN-релогин веба «не применим» к нативному клиенту — на 401 нативный
/// клиент должен сразу разлогинить и показать экран входа. Это подписка на
/// `.taskFlowUnauthorized` ниже, которую рассылает `APIClient` при любом 401.
@MainActor
@Observable
public final class SessionStore {
    public private(set) var currentUser: ApiUser?
    public private(set) var isBootstrapping = true
    public var errorMessage: String?

    public var isAuthenticated: Bool { currentUser != nil }

    private let apiClient: APIClient
    /// `nonisolated(unsafe)`: `deinit` у `@MainActor`-класса сам нонизолирован
    /// (объект может освобождаться с любого потока), поэтому обычное
    /// MainActor-изолированное свойство в нём недоступно без `await`, а
    /// `deinit` его дать не может. Безопасно здесь: пишется один раз в
    /// `init`, читается только в `deinit`, гонки нет.
    private nonisolated(unsafe) var unauthorizedObserver: NSObjectProtocol?

    public init(apiClient: APIClient) {
        self.apiClient = apiClient
        unauthorizedObserver = NotificationCenter.default.addObserver(
            forName: .taskFlowUnauthorized, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.currentUser = nil
                // Токен истёк — сессии больше нет: локальную копию чужих
                // данных тоже убираем.
                try? LocalStore.shared.clearAll()
            }
        }
    }

    deinit {
        if let unauthorizedObserver {
            NotificationCenter.default.removeObserver(unauthorizedObserver)
        }
    }

    /// Один раз при старте приложения. Токен в Keychain не значит «сессия
    /// жива» — 30-дневный JWT мог истечь, пока приложение не запускали,
    /// поэтому проверяем его `GET /auth/me`, а не доверяем на слово.
    public func bootstrap() async {
        defer { isBootstrapping = false }
        #if DEBUG
        // Отладочный вход: сервер выдаёт постоянный api_token, который живёт
        // в том же заголовке `Authorization`, что и JWT. Токен передаётся
        // переменной окружения при запуске в симуляторе — так экраны можно
        // посмотреть, не вводя руками пароль и ничего не зашивая в код.
        // Только для отладочной сборки: в релиз этот путь не попадает.
        if let debugToken = ProcessInfo.processInfo.environment["TASKFLOW_DEBUG_TOKEN"],
           debugToken.isEmpty == false {
            KeychainService.shared.token = debugToken
        }
        #endif
        guard KeychainService.shared.token != nil else {
            // Токена нет — пробуем войти без пароля, как это делает веб в
            // домашней сети. Снаружи сервер отвечает 404, тогда просто
            // покажем форму входа.
            await tryLanLogin()
            if currentUser == nil { await tryBiometricOnLaunch() }
            return
        }
        do {
            currentUser = try await apiClient.me()
        } catch {
            // 401 уже почистил Keychain внутри APIClient. На прочие ошибки
            // (например, сервер недоступен при старте) токен НЕ трогаем —
            // не разлогинивать только из-за того, что сеть/сервер сейчас
            // недоступны.
            currentUser = nil
            // Дома вход без пароля положен владельцу всегда (владелец
            // 30.11.2026: «не пускает на авторизации из домашней сети»).
            // Раньше он пробовался только когда токена нет вовсе: одного
            // неудачного старта при лежащем сервере хватало, чтобы получить
            // форму с паролем, из которой уже не выбраться. Снаружи дома
            // сервер отвечает 404, и форма остаётся — это не сбой.
            await tryLanLogin()
            if currentUser == nil { await tryBiometricOnLaunch() }
        }
    }

    /// Есть ли сохранённые в Keychain учётные данные для Face ID/Touch ID.
    public var canUseBiometricLogin: Bool {
        KeychainService.shared.biometryEnabled && KeychainService.shared.biometryCredentials != nil
    }

    private func biometryAvailable() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    /// Проверить биометрию и войти сохранёнными учётными данными.
    /// silent — при отмене/ошибке в фоне при старте не показывать баннер.
    @discardableResult
    private func authenticateWithBiometrics(silent: Bool) async -> Bool {
        guard let credentials = KeychainService.shared.biometryCredentials else { return false }
        let context = LAContext()
        context.localizedCancelTitle = "Ввести пароль"
        var evalError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &evalError) else {
            if !silent { errorMessage = "Face ID недоступен на этом устройстве" }
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Вход в TaskFlow"
            )
            guard ok else { return false }
            let response = try await apiClient.login(email: credentials.login, password: credentials.password)
            KeychainService.shared.token = response.token
            currentUser = response.user
            errorMessage = nil
            return true
        } catch let error as LAError where error.code == .userCancel || error.code == .systemCancel || error.code == .appCancel {
            return false
        } catch {
            if !silent { errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription }
            return false
        }
    }

    /// Автоматическая попытка входа по Face ID при запуске, когда токен
    /// пропал (например, после переустановки приложения).
    private func tryBiometricOnLaunch() async {
        guard canUseBiometricLogin else { return }
        await authenticateWithBiometrics(silent: true)
    }

    /// Явный вход по Face ID с экрана входа.
    public func loginWithBiometrics() async {
        errorMessage = nil
        guard canUseBiometricLogin else {
            errorMessage = "Вход по Face ID не настроен — войдите по логину и паролю."
            return
        }
        await authenticateWithBiometrics(silent: false)
    }

    /// Вход без пароля из домашней сети. Молчаливый: не удалось — просто
    /// остаёмся без сессии, ошибку владельцу не показываем (снаружи дома
    /// это НЕ сбой, а ожидаемый 404).
    private func tryLanLogin() async {
        do {
            let response = try await apiClient.lanLogin()
            KeychainService.shared.token = response.token
            currentUser = response.user
        } catch {
            currentUser = nil
        }
    }

    public func login(email: String, password: String) async {
        errorMessage = nil
        do {
            let response = try await apiClient.login(email: email, password: password)
            KeychainService.shared.token = response.token
            currentUser = response.user
            // Сохраняем учётные данные для Face ID в Keychain: тогда после
            // переустановки приложения вход по лицу сработает без пароля.
            if KeychainService.shared.biometryEnabled && biometryAvailable() {
                KeychainService.shared.saveBiometryCredentials(login: email, password: password)
            }
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Вход по QR-коду привязки — `taskflow://pair?…` с сервера.
    ///
    /// Нужен ровно в одном случае: токен устройства пропал (переустановка
    /// приложения, выход, ответ 401 и очистка связки ключей), а домашний вход
    /// без пароля выключен по требованию владельца — `/auth/lan` отвечает
    /// 404, и вместо тихого входа приложение показывает форму с паролем.
    /// Код выписывает сервер (`npx tsx scripts/pairing-code.ts` или
    /// «Настройки → Параметры»), он одноразовый и живёт 5 минут.
    @discardableResult
    public func pairDevice(code rawCode: String) async -> Bool {
        errorMessage = nil
        guard let code = PairingLink.normalizedCode(rawCode) else {
            // Сообщение объясняет формат, а не просто «ошибка»: человек мог
            // скопировать ссылку не целиком или вставить чужой текст.
            errorMessage = "Код привязки — 32 hex-символа из QR. Скопируйте код или ссылку целиком."
            return false
        }
        do {
            let token = try await apiClient.pairDevice(
                code: code,
                installId: DevicePairing.installId(),
                deviceName: PairingLink.deviceName
            )
            KeychainService.shared.token = token
            // Сервер в обмене отдаёт только `{id, name, role}` — полного
            // пользователя для интерфейса там нет, поэтому читаем его тем же
            // `GET /auth/me`, что и при обычном старте.
            currentUser = try await apiClient.me()
            return true
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    public func logout() {
        KeychainService.shared.token = nil
        currentUser = nil
        // Локальная база — копия данных сервера. После выхода чужая
        // переписка и чужие задачи не должны остаться на телефоне.
        try? LocalStore.shared.clearAll()
    }
}
