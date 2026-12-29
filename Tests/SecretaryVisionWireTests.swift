import Foundation
#if !SECRETARY_VISION_STAND
import XCTest
@testable import TaskFlow
#endif

private enum SecretaryVisionWireChecks {
    static func run() throws {
        let token = try JSONDecoder().decode(SecretaryVisionToken.self, from: Data(#"{"url":"wss://vision.example-tailnet.ts.net:8463","room":"taskflow-vision-1","cameraToken":"token"}"#.utf8))
        precondition(token.isPrivateVisionEndpoint)
        for bad in ["wss://voice.livekit.cloud", "ws://vision.example-tailnet.ts.net", "wss://vision.example-tailnet.ts.net@evil.example", "wss://vision.example-tailnet.ts.net/other"] {
            precondition(!SecretaryVisionToken(url: bad, room: "taskflow-vision-1", cameraToken: "token").isPrivateVisionEndpoint)
        }
        let valid = Data(#"{"sequence":1,"width":640,"height":480,"objects":[{"label":"speaker","confidence":0.8,"x":0.2,"y":0.3,"w":0.1,"h":0.4}]}"#.utf8)
        var state = SecretaryVisionFrameState()
        precondition(state.accept(valid))
        precondition(state.latest?.objects.first?.label == "speaker")
        precondition(!state.accept(valid))
        precondition(!state.accept(Data(repeating: 65, count: 17000)))
        let bad = Data(#"{"sequence":2,"width":640,"height":480,"objects":[{"label":"speaker","confidence":0.8,"x":0.9,"y":0.3,"w":0.2,"h":0.4}]}"#.utf8)
        precondition(!state.accept(bad))
        precondition(state.latest?.sequence == 1)
        print("Vision wire checks passed")
    }
}

#if SECRETARY_VISION_STAND
@main struct SecretaryVisionWireStand { static func main() throws { try SecretaryVisionWireChecks.run() } }
#else
final class SecretaryVisionWireTests: XCTestCase {
    func testWireValidation() throws { try SecretaryVisionWireChecks.run() }
}
#endif
