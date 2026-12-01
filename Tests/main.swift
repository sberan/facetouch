import Foundation
import Vision

var checks = 0
let detector = FaceTouchDetector(onResult: { _ in }, onCheckStarted: { checks += 1 })
detector.setBatteryPower(true)
detector.resume()
assert(detector.paused && checks == 0, "Resume must not bypass battery pause")
detector.setBatteryPower(false)
assert(!detector.paused && checks == 1, "AC power should resume monitoring")
detector.pause()
detector.setBatteryPower(true)
detector.setBatteryPower(false)
assert(detector.paused && checks == 1, "Power changes must preserve manual pause")
detector.setBatteryPower(true)
detector.pauseFor(0.01)
RunLoop.main.run(until: Date().addingTimeInterval(0.05))
assert(detector.paused && checks == 1, "Timed resume must not bypass battery pause")
detector.setBatteryPower(false)
assert(!detector.paused && checks == 2, "Expired timed pause should resume on AC")
detector.stop()
print("Battery pause/resume checks passed")

// A lone confident landmark on fabric must not count as a hand or a touch.
let face = VNFaceObservation(boundingBox: CGRect(x: 0.4, y: 0.4, width: 0.25, height: 0.35))
func joint(_ x: CGFloat, _ y: CGFloat, confidence: Float = 0.95) -> HandJoint {
    HandJoint(location: CGPoint(x: x, y: y), confidence: confidence)
}
func touches(_ points: [VNHumanHandPoseObservation.JointName: HandJoint]) -> Bool {
    handTouchesFace(bones: handBones(joints: points), face: face, aspect: 16.0 / 9.0)
}
let loneWrist: [VNHumanHandPoseObservation.JointName: HandJoint] = [.wrist: joint(0.52, 0.6)]
assert(handBones(joints: loneWrist).isEmpty && !touches(loneWrist), "An isolated wrist must not become five phantom hand bones")
let scatteredTips: [VNHumanHandPoseObservation.JointName: HandJoint] = [
    .wrist: joint(0.52, 0.2), .indexTip: joint(0.5, 0.6), .middleTip: joint(0.53, 0.62),
    .ringTip: joint(0.55, 0.59), .littleTip: joint(0.57, 0.57)
]
assert(handBones(joints: scatteredTips).isEmpty && !touches(scatteredTips), "Disconnected guesses must not form a hand")
let finger: [VNHumanHandPoseObservation.JointName: HandJoint] = [
    .indexMCP: joint(0.5, 0.46), .indexPIP: joint(0.5, 0.54),
    .indexDIP: joint(0.5, 0.59), .indexTip: joint(0.5, 0.64)
]
assert(touches(finger), "A confident finger on the face must still alert")
var partialFinger = finger
partialFinger.removeValue(forKey: .indexMCP)
assert(touches(partialFinger), "A visible finger must work even when the wrist and knuckle are hidden")
let uncertainFinger = finger.mapValues { HandJoint(location: $0.location, confidence: 0.4) }
assert(handBones(joints: uncertainFinger).isEmpty && !touches(uncertainFinger), "Low-confidence fabric guesses must be ignored")
var brokenFinger = finger
brokenFinger[.indexPIP] = joint(0.5, 0.54, confidence: 0.2)
assert(handBones(joints: brokenFinger).isEmpty, "Do not bridge gaps between uncertain joints")
let collapsedFinger = finger.mapValues { _ in joint(0.5, 0.6) }
assert(handBones(joints: collapsedFinger).isEmpty, "Coincident points must not masquerade as a finger")
var distantFinger = finger.mapValues { HandJoint(location: CGPoint(x: 0.9, y: $0.location.y), confidence: $0.confidence) }
distantFinger[.thumbTip] = joint(0.5, 0.6)
assert(!handBones(joints: distantFinger).isEmpty && !touches(distantFinger), "A real finger away from the face must not validate an isolated false point on the face")
print("Hand detection regression checks passed")
