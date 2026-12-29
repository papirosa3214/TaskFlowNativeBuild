import Foundation

struct SecretaryPoseJoint: Codable, Sendable {
    let name: String
    let x: Double
    let y: Double
    let confidence: Double
    var valid: Bool { !name.isEmpty && name.count <= 60 && [x,y,confidence].allSatisfy { $0.isFinite && (0...1).contains($0) } }
}
struct SecretaryPoseObservation: Codable, Sendable {
    let kind: String // hand, person, animal (cat/dog body pose model)
    let gesture: String?
    let motion: String?
    let joints: [SecretaryPoseJoint]
}
struct SecretaryPoseFrame: Codable, Sendable {
    let sequence: Int
    let width: Int
    let height: Int
    let observations: [SecretaryPoseObservation]
}

enum SecretaryPoseMath {
    private static func dist(_ a: SecretaryPoseJoint,_ b: SecretaryPoseJoint) -> Double { hypot(a.x-b.x,a.y-b.y) }
    private static func map(_ points:[SecretaryPoseJoint]) -> [String:SecretaryPoseJoint] {
        Dictionary(points.filter{ $0.valid && $0.confidence >= 0.4 }.map { ($0.name,$0) }, uniquingKeysWith: { first,_ in first })
    }
    /// Conservative geometry heuristics, not a trained action classifier.
    static func gesture(_ points:[SecretaryPoseJoint]) -> String? {
        let m=map(points)
        guard let wrist=m["wrist"],let index=m["indexMCP"],let little=m["littleMCP"] else { return nil }
        let palmWidth=dist(index,little)
        guard palmWidth > 0.015 else { return nil }
        if let thumb=m["thumbTip"],let finger=m["indexTip"],dist(thumb,finger)/palmWidth < 0.23 { return "pinch" }
        var extended:[Bool]=[]
        for name in ["index","middle","ring","little"] {
            guard let tip=m[name+"Tip"],let pip=m[name+"PIP"],let mcp=m[name+"MCP"] else { return nil }
            // Straight fingers extend away from both the palm and knuckle.
            let radial=dist(tip,wrist)-dist(pip,wrist), length=dist(tip,mcp)
            if radial>palmWidth*0.15 && length>palmWidth*0.5 { extended.append(true) }
            else if radial < palmWidth*0.03 { extended.append(false) }
            else { return nil }
        }
        if extended.allSatisfy({$0}) { return "open_palm" }
        if extended.allSatisfy({!$0}) { return "closed_fist" }
        if extended == [true,false,false,false] { return "index_extended" }
        return nil
    }
    static func center(_ points:[SecretaryPoseJoint]) -> (Double,Double)? {
        let valid=points.filter{$0.valid && $0.confidence>=0.4}
        guard valid.count>=3 else { return nil }
        return (valid.map(\.x).reduce(0,+)/Double(valid.count),valid.map(\.y).reduce(0,+)/Double(valid.count))
    }
    static func match(current:[SecretaryPoseJoint], candidates:[[SecretaryPoseJoint]]) -> [SecretaryPoseJoint]? {
        guard let origin=center(current) else { return nil }
        let ranked=candidates.compactMap{ points -> (Double,[SecretaryPoseJoint])? in
            guard let c=center(points) else { return nil }; return (hypot(c.0-origin.0,c.1-origin.1),points)
        }.sorted{$0.0<$1.0}
        guard let nearest=ranked.first,nearest.0<0.25,ranked.count==1 || ranked[1].0-nearest.0>0.04 else{return nil}
        return nearest.1
    }
    /// Reports change in frame coordinates; camera motion may also cause it.
    static func motion(current:[SecretaryPoseJoint],previous:[SecretaryPoseJoint]) -> String? {
        let a=map(current),b=map(previous),names=Set(a.keys).intersection(b.keys)
        guard names.count>=3 else{return nil}
        let aa=names.compactMap{a[$0]},bb=names.compactMap{b[$0]}
        guard let ca=center(aa),let cb=center(bb) else{return nil}
        let shape=zip(aa,bb).map{hypot(($0.x-ca.0)-($1.x-cb.0),($0.y-ca.1)-($1.y-cb.1))}.reduce(0,+)/Double(names.count)
        if shape>0.025{return "pose_changed"}
        if hypot(ca.0-cb.0,ca.1-cb.1)>0.025{return "position_changed"}
        return "steady_in_frame"
    }
}
