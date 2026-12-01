import Foundation

/// Internal document references are handled by app navigation, never by iOS openURL.
enum ChatMaterialDestination: Equatable {
    case note(String)
    case task(String)
    /// Файл по пути из ответа роли: открывается экраном файла, а не системой
    /// (владелец 01.12.2026). Путь и номер строки уже проставлены сервером.
    case file(path: String, line: Int?)
    case web(URL)

    static func resolve(_ reference: String, kind: String = "document") -> Self? {
        let value = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        // Compatibility with documents sent before roles returned note:// links.
        if ["document", "artifact"].contains(kind), UUID(uuidString: value) != nil { return .note(value) }
        // Ссылку на файл пишет сервер: `filepath:<путь>[:<строка>]`. Своя схема,
        // а не `file://`: системный обработчик на телефоне бесполезен, а путь
        // бывает относительным — его разрешает сервер по известным папкам.
        if value.hasPrefix("filepath:") {
            let rest = String(value.dropFirst("filepath:".count))
            // `filepath://host/…` — не наш путь: два слэша в начале означают хост.
            guard !rest.isEmpty, !rest.contains(" "), !rest.hasPrefix("//") else { return nil }
            // Номер строки — хвост `:12` или диапазон `:12-15` (берём первое число).
            let parts = rest.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count > 1, let tail = parts.last,
               tail.allSatisfy({ $0.isNumber || $0 == "-" }), tail.first?.isNumber == true {
                let path = parts.dropLast().joined(separator: ":")
                let line = Int(tail.split(separator: "-").first.map(String.init) ?? "")
                guard !path.isEmpty, !path.hasSuffix(":") else { return nil }
                return .file(path: path, line: line.flatMap { $0 > 0 ? $0 : nil })
            }
            return .file(path: rest, line: nil)
        }
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return nil }
        if ["http", "https"].contains(scheme), let host = url.host, !host.isEmpty { return .web(url) }
        // Legacy role replies used taskflow://note/UUID before note://UUID.
        if scheme == "taskflow", url.host?.lowercased() == "note",
           url.query == nil, url.fragment == nil, url.user == nil,
           url.password == nil, url.port == nil {
            let id = String(url.path.dropFirst())
            guard UUID(uuidString: id) != nil else { return nil }
            return .note(id)
        }
        guard ["note", "task"].contains(scheme), let id = url.host,
              UUID(uuidString: id) != nil, url.path.isEmpty || url.path == "/",
              url.query == nil, url.fragment == nil, url.user == nil, url.port == nil else { return nil }
        return scheme == "note" ? .note(id) : .task(id)
    }
}
