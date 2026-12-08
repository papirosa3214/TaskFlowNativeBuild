import SDWebImageSwiftUI
import SwiftUI

/// Бригада плана стопкой: впереди один, остальные выглядывают сзади.
/// Стопка лежит неподвижно; вперёд выходит следующий только после того,
/// как владелец посмотрел всех по долгому нажатию (`front` двигает `TFAvatar`).
struct TFTeamAvatarStack: View {
    @AppStorage(TeamAvatarAppearance.storageKey) private var avatarAppearance = "current"
    @AppStorage(TeamAvatarAnimation.storageKey) private var avatarsAnimated = false
    let ids: [String]
    let urls: [String]
    let side: CGFloat
    let front: Int

    private var shown: [String] {
        Array(ids.prefix(4))
    }

    private var roleAppearance: TeamAvatarAppearance {
        TeamAvatarAppearance(rawValue: avatarAppearance) ?? .current
    }

    var body: some View {
        let front = front % shown.count
        let step = side * 0.08
        ZStack {
            ForEach(0 ..< shown.count, id: \.self) { depth in
                // depth 0 — передний; дальше уходят назад и вправо
                let idx = (front + depth) % shown.count
                avatar(shown[idx], url: (idx < urls.count && !urls[idx].isEmpty) ? urls[idx] : (AvatarDirectory.shared.urls[shown[idx]] ?? ""))
                    .frame(width: side * 0.92, height: side * 0.92)
                    .offset(x: CGFloat(depth) * step - CGFloat(shown.count - 1) * step / 2,
                            y: 0)
                    .zIndex(Double(shown.count - depth))
            }
        }
        .frame(width: side, height: side)
        .animation(.easeInOut(duration: 0.4), value: front)
    }

    @ViewBuilder private func avatar(_ id: String, url: String) -> some View {
        if let asset = RoleAvatarAsset.imageName(forUserID: id, appearance: roleAppearance) {
            let loop = avatarsAnimated ? RoleAvatarAsset.loopName(forUserID: id, appearance: roleAppearance) : nil
            TFRolePortrait(role: RoleAvatarAsset.role(forUserID: id), imageAsset: asset,
                           loopName: loop, side: side * 0.92)
                .overlay(Circle().stroke(Color.tfBackground, lineWidth: 1.5))
        } else if !url.isEmpty, let full = TFAvatar.fullURL(url) {
            AnimatedImage(url: full, placeholder: { Circle().fill(Color.tfFixedNeutralRaised) })
                .resizable().scaledToFill()
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.tfBackground, lineWidth: 1.5))
        } else {
            Circle().fill(Color.tfFixedNeutralRaised)
        }
    }
}
