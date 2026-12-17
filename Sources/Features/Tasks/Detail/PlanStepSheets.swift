import SwiftUI
import UIKit

/// Роль в выборе исполнителя шага.
struct PlanRoleOption: Identifiable, Hashable {
    let key: String
    let title: String
    var id: String { key }
}
