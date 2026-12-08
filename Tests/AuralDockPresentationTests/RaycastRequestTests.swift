import Foundation
import Testing
@testable import AuralDockPresentation

struct RaycastRequestTests {
    private func parse(_ query: String) -> RaycastRequest? {
        RaycastRequest.parse(URL(string: "auraldock://raycast/v1?" + query)!)
    }
    @Test func exactCommands() {
        #expect(parse("op=gain&bundle=com.apple.Music&profile=work&percent=1") == .gain(bundle: "com.apple.Music", profile: "work", percent: 1))
        #expect(parse("op=gain&bundle=com.apple.Music&profile=work&percent=100") == .gain(bundle: "com.apple.Music", profile: "work", percent: 100))
        #expect(parse("op=mute&bundle=app&profile=work&muted=false") == .mute(bundle: "app", profile: "work", muted: false))
        #expect(parse("op=route&direction=input&uid=USB%20Mic%2F%26") == .route(direction: "input", uid: "USB Mic/&"))
        #expect(parse("op=profile&id=CaseSensitiveID") == .profile(id: "CaseSensitiveID"))
        #expect(parse("op=meeting&enabled=true") == .meeting(enabled: true))
        #expect(parse("op=mute-microphones") == .muteMicrophones)
        #expect(parse("op=refresh") == .refresh)
    }
    @Test func invalidOrAmbiguousRequests() {
        for query in [
            "op=gain&bundle=app&profile=work&percent=101",
            "op=gain&bundle=app&profile=work&percent=-1",
            "op=gain&bundle=app&profile=work&percent=1.0",
            "op=gain&bundle=app&profile=work&percent=NaN",
            "op=gain&bundle=app&percent=40",
            "op=mute&bundle=app&profile=work&muted=toggle",
            "op=route&direction=other&uid=device",
            "op=route&direction=output&uid=",
            "op=meeting&enabled=TRUE",
            "op=refresh&op=mute-microphones",
            "op=refresh&extra=yes",
            "op=profile&id=%00",
            "op=profile&id=" + String(repeating: "a", count: 513)
        ] { #expect(parse(query) == nil) }
    }
    @Test func wrongTransportAndVersionAreRejected() {
        for value in [
            "https://raycast/v1?op=refresh",
            "auraldock://raycast/v2?op=refresh",
            "auraldock://raycast/v1/extra?op=refresh",
            "auraldock://other/v1?op=refresh",
            "auraldock://user@raycast/v1?op=refresh",
            "auraldock://raycast:9999/v1?op=refresh",
            "auraldock://raycast/v1?op=refresh#fragment"
        ] { #expect(RaycastRequest.parse(URL(string: value)!) == nil) }
    }
    @Test func snapshotRoundTrip() throws {
        let state = RaycastSnapshot(updatedAt: 123, profileID: "work", meeting: true, bypassed: false,
            apps: [.init(bundle: "app", name: "Player", percent: 1, muted: false, armed: true)],
            devices: [.init(uid: "device", name: "Speaker", direction: "output", selected: true)],
            profiles: [.init(id: "work", name: "Work")])
        #expect(state.version == 1)
        #expect(try JSONDecoder().decode(RaycastSnapshot.self, from: JSONEncoder().encode(state)) == state)
    }
}
