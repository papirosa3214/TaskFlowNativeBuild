import Foundation

/// Роль в фильтре памяти.
struct PlanRoleOption: Identifiable, Hashable {
    let key: String
    let title: String
    var id: String { key }
}
