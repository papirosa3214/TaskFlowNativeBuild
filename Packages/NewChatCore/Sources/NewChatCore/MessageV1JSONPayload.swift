/// Проверка payload без рекурсии: парсер JSON допускает Double.infinity
/// для 1e400, но wire-контракт v1 требует конечных JSON-чисел, как сервер.
enum MessageV1JSONPayload {
    static func isValid(_ value: JSONValue) -> Bool {
        var pending = [value]
        while let current = pending.popLast() {
            switch current {
            case .number(let number):
                if !number.isFinite { return false }
            case .array(let values):
                pending.append(contentsOf: values)
            case .object(let values):
                pending.append(contentsOf: values.values)
            case .string, .bool, .null:
                break
            }
        }
        return true
    }
}
