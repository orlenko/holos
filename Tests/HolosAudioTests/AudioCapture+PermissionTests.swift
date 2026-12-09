import Testing
@testable import HolosAudio

@MainActor
struct AudioCapturePermissionTests {
    @Test(arguments: [false, true])
    func noninteractiveCaptureOnlyChecksExistingAuthorization(authorized: Bool) async {
        let result = await AudioCapture.authorizeMicrophone(allowPrompt: false, isAuthorized: { authorized }, request: {
            Issue.record("A noninteractive start must not request microphone permission.")
            return !authorized
        })
        #expect(result == authorized)
    }

    @Test func anInteractiveRecordingUsesTheUsualPermissionRequest() async {
        let result = await AudioCapture.authorizeMicrophone(allowPrompt: true, isAuthorized: { false }, request: { true })
        #expect(result)
    }
}
