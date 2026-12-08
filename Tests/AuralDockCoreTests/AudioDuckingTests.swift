import Foundation
import AuralDockCore
import Testing

struct AudioDuckingTests {
    @Test func attackReleaseAndMissingObservation() {
        var state = AudioDuckingState()
        let rule = AudioDuckingRule(triggerBundleID: "voice", targetBundleID: "music", level: 0.25)
        let date = Date(timeIntervalSince1970: 100)
        let checkedObservation1 = state.evaluate(profileID: "work", rules: [rule], playing: ["voice"], at: date).isEmpty
        #expect(checkedObservation1)
        let checkedObservation2 = state.evaluate(profileID: "work", rules: [rule], playing: ["voice"], at: date.addingTimeInterval(0.5)) == ["music": 0.25]
        #expect(checkedObservation2)
        let checkedObservation3 = state.evaluate(profileID: "work", rules: [rule], playing: [], at: date.addingTimeInterval(1)) == ["music": 0.25]
        #expect(checkedObservation3)
        let checkedObservation4 = state.evaluate(profileID: "work", rules: [rule], playing: [], at: date.addingTimeInterval(2.6)).isEmpty
        #expect(checkedObservation4)
        _ = state.evaluate(profileID: "work", rules: [rule], playing: ["voice"], at: date.addingTimeInterval(3))
        _ = state.evaluate(profileID: "work", rules: [rule], playing: ["voice"], at: date.addingTimeInterval(3.5))
        let checkedObservation5 = state.evaluate(profileID: "work", rules: [rule], playing: nil, at: date.addingTimeInterval(4)).isEmpty
        #expect(checkedObservation5)
    }
    @Test func strongestRuleWinsAndProfileChangesReset() {
        var state = AudioDuckingState()
        let a = AudioDuckingRule(triggerBundleID: "a", targetBundleID: "music", level: 0.5)
        let b = AudioDuckingRule(triggerBundleID: "b", targetBundleID: "music", level: 0.2)
        let date = Date()
        _ = state.evaluate(profileID: "work", rules: [a,b], playing: ["a","b"], at: date)
        let checkedObservation6 = state.evaluate(profileID: "work", rules: [a,b], playing: ["a","b"], at: date.addingTimeInterval(0.5)) == ["music": 0.2]
        #expect(checkedObservation6)
        let checkedObservation7 = state.evaluate(profileID: "home", rules: [a,b], playing: ["a","b"], at: date.addingTimeInterval(1)).isEmpty
        #expect(checkedObservation7)
        #expect(!AudioDuckingRule(triggerBundleID: "a", targetBundleID: "a").isValid)
        #expect(!AudioDuckingRule(triggerBundleID: "a", targetBundleID: "b", level: .nan).isValid)
    }
}
