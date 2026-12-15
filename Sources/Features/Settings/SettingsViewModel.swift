import Foundation
import Observation
import LocalAuthentication

/// Вью-модель `SettingsScreen` — spec/SCREENS-2.md §6.
///
/// Профиль читается из `SessionStore` (общий стор, инъекция через
/// `@Environment`, как у `TodayViewModel`), а вот тема/биометрия — ЛОКАЛЬНЫЕ
/// настройки устройства (спец §6: «сохраняются на устройстве»), под которые
/// в `Core` пока нет общего хранилища настроек. По задаче: «если готового
/// способа хранения ещё нет — положи в UserDefaults у себя и отметь это в
/// отчёте» — так и сделано, ключи ниже.
@MainActor
@Observable
final class SettingsViewModel {
    private let apiClient: APIClient

    /// Биометрия — spec §6: строка видна только если физически доступна.
    var biometryKind: LABiometryType = .none
    var isBiometryAvailable: Bool { biometryKind != .none }
    var biometryLabel: String {
        biometryKind == .faceID ? "Вход по Face ID" : "Вход по Touch ID"
    }
    var isBiometryEnabled: Bool {
        didSet {
            KeychainService.shared.biometryEnabled = isBiometryEnabled
            if !isBiometryEnabled { KeychainService.shared.clearBiometryCredentials() }
        }
    }

    /// Своя экранная клавиатура (`Sources/Keyboard/`, пишет другой
    /// исполнитель) — ключ зафиксирован здесь, поскольку раздел «Пользовательские
    /// настройки» — моя территория. Имя ключа — в отчёт оркестратору, чтобы
    /// исполнитель клавиатуры читал/писал именно его через `UserDefaults.standard`,
    /// а не заводил свой параллельный.
    ///
    /// 18.10.2026, владелец: строку тумблера «Своя клавиатура» в настройках
    /// заменили на «Таббар-пилюля» — клавиатура в приложении не показывалась, а
    /// ручка была пустой. Свойство и ключ остались (чтобы не отменять решение
    /// владельца), но читателей в коде нет: таргета клавиатуры в `project.yml`
    /// и каталога `Sources/Keyboard/` в репозитории нет (сверено 14.11.2026).
    var isCustomKeyboardEnabled: Bool {
        didSet { UserDefaults.standard.set(isCustomKeyboardEnabled, forKey: Self.customKeyboardKey) }
    }

    var errorMessage: String?

    static let customKeyboardKey = "taskflow_custom_keyboard_enabled"
    private static let biometryKey = "taskflow_settings_biometry_enabled"

    init(apiClient: APIClient = APIClient()) {
        self.apiClient = apiClient
        // Раньше тумблер жил в UserDefaults и сбрасывался при переустановке.
        // Переносим выключенное состояние в Keychain, а по умолчанию Face ID
        // включён (учётные данные сохранятся после первого входа по паролю).
        if let legacy = UserDefaults.standard.object(forKey: Self.biometryKey) as? Bool, legacy == false {
            KeychainService.shared.biometryEnabled = false
        }
        isBiometryEnabled = KeychainService.shared.biometryEnabled
        // Своя клавиатура по умолчанию выключена: пока она не проверена на
        // живом телефоне, системная остаётся основной.
        isCustomKeyboardEnabled = UserDefaults.standard.bool(forKey: Self.customKeyboardKey)
        detectBiometry()
    }

    private func detectBiometry() {
        let context = LAContext()
        var evalError: NSError?
        // `canEvaluatePolicy` не запрашивает разрешение — только проверяет
        // физическое наличие сенсора, ровно то, что нужно строке-условию
        // «биометрия физически доступна» (spec §6).
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &evalError)
        biometryKind = context.biometryType
    }

    /// `PUT /auth/profile` уже есть в `APIClient+Auth.swift`
    /// (`updateProfile(name:avatarColor:)`) — вызывается прямо отсюда.
    /// `SessionStore.currentUser` при этом НЕ обновляется: свойство
    /// `private(set)`, публичного метода «обновить текущего пользователя»
    /// в сторе нет (только `login`/`logout`/`bootstrap`). Правка чужого
    /// файла не по адресу этой папки, поэтому `SettingsScreen` держит свой
    /// локальный override поверх `session.currentUser` для немедленного
    /// отображения — до следующего перезапуска приложения (новый
    /// `bootstrap()` подтянет актуальное с сервера). Гэп — в отчёт
    /// оркестратору: стоило бы завести `SessionStore.refreshProfile()`.
    func saveProfile(
        name: String,
        avatarColor: String?,
        email: String? = nil,
        password: String? = nil,
        currentPassword: String? = nil
    ) async throws -> ApiUser {
        try await apiClient.updateProfile(
            name: name, avatarColor: avatarColor, email: email,
            password: password, currentPassword: currentPassword
        )
    }

    func uploadAvatar(data: Data, mime: String) async throws -> String {
        try await apiClient.uploadAvatar(data: data, mime: mime).avatarUrl
    }

    func deleteAvatar() async throws {
        try await apiClient.deleteAvatar()
    }
}
