public struct RecoveryDecision: Equatable, Sendable {
    public let code: Incident.Code
    public let targetUID: String?
    public let usesFallback: Bool
}

public enum RecoveryPolicy {
    public static func evaluate(_ direction: Direction, lostUID: String, inventory: Inventory,
                                profile: Profile) -> RecoveryDecision {
        let code: Incident.Code = direction == .output ? .outputMissing :
            (inventory.endpoint(lostUID, for: .input) == nil ? .inputMissing : .inputChanged)
        let preferred = direction == .input ? profile.inputUID : lostUID
        if let uid = inventory.endpoint(preferred, for: direction)?.id {
            return RecoveryDecision(code: code, targetUID: uid, usesFallback: false)
        }
        let fallbacks = direction == .input ? profile.inputFallbacks : profile.outputFallbacks
        let fallback = fallbacks.first {
            (direction == .input || $0.approvedForPrivateAudio) &&
                inventory.endpoint($0.uid, for: direction) != nil
        }
        return RecoveryDecision(code: code, targetUID: fallback?.uid, usesFallback: fallback != nil)
    }
}
