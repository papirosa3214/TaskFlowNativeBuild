import UIKit
import XCTest
@testable import TaskFlow

final class RoleAvatarAssetTests: XCTestCase {
    func testKnownAgentAccountsResolveToBundledPortraits() {
        let expected = [
            "role_architect": "RoleAvatarArchitect",
            "role_builder": "RoleAvatarBuilder",
            "role_qa": "RoleAvatarQA",
            "role_researcher": "RoleAvatarResearcher",
            "role_analyst": "RoleAvatarAnalyst",
            "role_critic_verifier": "RoleAvatarCriticVerifier",
            "role_designer": "RoleAvatarDesigner",
            "role_infra_engineer": "RoleAvatarInfraEngineer",
            "u-secretary": "RoleAvatarSecretary"
        ]
        for (userID, asset) in expected {
            XCTAssertEqual(RoleAvatarAsset.imageName(forUserID: userID), asset)
            guard let image = UIImage(named: asset) else {
                return XCTFail("Missing bundled portrait: \(asset)")
            }
            XCTAssertLessThan(alpha(in: image, x: 0, y: 0), 10, "Opaque corner: \(asset)")
        }
    }

    /// У «Инженера .110» портрет есть только в комплекте «Иллюстрация».
    /// В «Плакате» и «Гравюре» его нет: там роль остаётся инициалами, как
    /// у владельца, — имя несуществующего ассета дало бы пустой кружок.
    func testInfraEngineerHasPortraitOnlyInIllustrationSet() {
        XCTAssertEqual(RoleAvatarAsset.imageName(for: "infra_engineer", appearance: .current),
                       "RoleAvatarInfraEngineer")
        XCTAssertNil(RoleAvatarAsset.imageName(for: "infra_engineer", appearance: .previous))
        XCTAssertNil(RoleAvatarAsset.imageName(for: "infra_engineer", appearance: .noir))
        XCTAssertEqual(RoleAvatarAsset.loopName(for: "infra_engineer", appearance: .current),
                       "RoleLoopInfraEngineer")
        XCTAssertNil(RoleAvatarAsset.loopName(for: "infra_engineer", appearance: .previous))
        XCTAssertNil(RoleAvatarAsset.loopName(for: "infra_engineer", appearance: .noir))
    }

    func testHumanAndUnknownAccountsKeepTheirExistingAvatarFallback() {
        XCTAssertNil(RoleAvatarAsset.imageName(forUserID: nil))
        XCTAssertNil(RoleAvatarAsset.imageName(forUserID: "owner-1"))
        XCTAssertNil(RoleAvatarAsset.imageName(forUserID: "role_reviewer"))
        XCTAssertNil(RoleAvatarAsset.imageName(forUserID: "role_architect_extra"))
    }

    func testExternalPhotoCropKeepsTheEditorFramingAtEverySize() throws {
        let saved = Data(#"{"scale":2,"dx":30,"dy":-60,"photo":"owned.jpg","shape":"circle"}"#.utf8)
        let crop = try JSONDecoder().decode(AvatarCrop.Value.self, from: saved)

        for (role, side) in [("pi", CGFloat(52)), ("hermes", 68), ("codex", 48), ("pi", 300)] {
            let offset = crop.offset(in: side, role: role, showsCustomPhoto: true)
            XCTAssertEqual(offset.width / side, 0.1, accuracy: 0.000001)
            XCTAssertEqual(offset.height / side, -0.2, accuracy: 0.000001)
        }
        XCTAssertEqual(crop.scale, 2)
    }

    func testCropKeepsExistingOffsetsForStaffAndNonPhotoPortraits() {
        let crop = AvatarCrop.Value(dx: 30, dy: -60, photo: "owned.jpg")
        let original = CGSize(width: 30, height: -60)

        XCTAssertEqual(crop.offset(in: 52, role: "secretary", showsCustomPhoto: true), original)
        XCTAssertEqual(crop.offset(in: 52, role: "architect", showsCustomPhoto: true), original)
        XCTAssertEqual(crop.offset(in: 52, role: nil, showsCustomPhoto: true), original)
        XCTAssertEqual(crop.offset(in: 52, role: "hermes", showsCustomPhoto: false), original)
    }

    private func alpha(in image: UIImage, x: Int, y: Int) -> UInt8 {
        guard let cgImage = image.cgImage,
              let pixel = cgImage.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))
        else { return .max }
        var rgba = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return .max }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return rgba[3]
    }
}
