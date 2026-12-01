import Foundation

/// Файл по пути из ответа роли: сервер уже решил, что это за файл
/// (владелец 01.12.2026). Телефон ничего не угадывает: путь пришёл ссылкой
/// `filepath:…`, сервер ответил «проект / машина / сервер» и абсолютным путём.
struct ChatFileResolve: Decodable {
    let kind: String
    let projectId: String?
    let projectName: String?
    let machine: String?
    let path: String
    let absolute: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case kind, machine, path, absolute, name
        case projectId = "project_id"
        case projectName = "project_name"
    }

    var isProject: Bool { kind == "project" }
}

/// Текст файла по пути вне проекта — тот же потолок 512 КБ и тот же признак
/// «двоичный, текста нет», что у файлов проекта.
struct ChatFileText: Decodable {
    let path: String
    let absolute: String?
    let machine: String?
    let size: Int
    let binary: Bool
    let text: String?
}
