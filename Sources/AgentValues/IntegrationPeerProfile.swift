/// The signed integration channel allowed to use an enrolled credential.
/// The retired MCP value is retained only to decode historical state without granting Apple authority.
public enum IntegrationPeerProfile: String, Codable, Sendable {
    case mcp
    case appleAutomation
}
