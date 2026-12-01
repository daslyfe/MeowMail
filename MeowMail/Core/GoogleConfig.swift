enum GoogleConfig {
    /// The iOS OAuth client ID from Google Cloud. It's public by design (iOS
    /// clients have no secret, and sign-in uses PKCE), so it ships in the app.
    /// Leave it empty to make the setup screen ask for one instead.
    static let clientID = "775501465298-erj5l1igf7p862mq958opu2op18h0g7p.apps.googleusercontent.com"

    static var isBuiltIn: Bool { !clientID.isEmpty }
}
