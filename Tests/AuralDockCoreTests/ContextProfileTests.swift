import Foundation
import AuralDockCore
import Testing

struct ContextProfileTests {
    @Test func overnightAndUnavailableObservations() {
        let rule = ContextProfileRule(profileID: "night", kind: .time, startMinute: 1320, endMinute: 360)
        #expect(ContextProfileObservation(playing: nil, foreground: nil, connected: nil, localMinute: 60).matches(rule))
        #expect(!ContextProfileObservation(playing: nil, foreground: nil, connected: nil, localMinute: 720).matches(rule))
        #expect(!ContextProfileObservation(playing: nil, foreground: nil, connected: nil, localMinute: 60)
            .matches(ContextProfileRule(profileID: "music", kind: .playing, value: "player")))
    }
    @Test func priorityDwellAndManualOverride() {
        var state = ContextProfileState()
        let a = ContextProfileRule(profileID: "work", kind: .playing, value: "a", priority: 10)
        let b = ContextProfileRule(profileID: "music", kind: .playing, value: "b", priority: 50)
        let observation = ContextProfileObservation(playing: ["a","b"], foreground: nil, connected: nil, localMinute: 0)
        let date = Date()
        let checkedObservation1 = state.evaluate(rules: [a,b], observation: observation, activeProfileID: "focus", at: date) == nil
        #expect(checkedObservation1)
        let checkedObservation2 = state.evaluate(rules: [a,b], observation: observation, activeProfileID: "focus", at: date.addingTimeInterval(1.1))?.id == b.id
        #expect(checkedObservation2)
        state.consume(b.id)
        let checkedObservation3 = state.evaluate(rules: [a,b], observation: observation, activeProfileID: "focus", at: date.addingTimeInterval(2)) == nil
        #expect(checkedObservation3)
    }
    @Test func routingChangesRequireConfirmation() {
        var a = Profile(name: "A")
        var b = Profile(name: "B")
        b.appMixes["player"] = AppMix(gain: 0.3)
        #expect(ContextProfilePolicy.routePolicyMatches(a,b))
        b.appMixes["player"]?.outputUID = "speaker"
        #expect(!ContextProfilePolicy.routePolicyMatches(a,b))
        a.appMixes["player"] = AppMix(outputUID: "speaker")
        #expect(ContextProfilePolicy.routePolicyMatches(a,b))
        b.guardInput = true
        #expect(!ContextProfilePolicy.routePolicyMatches(a,b))
    }
}
