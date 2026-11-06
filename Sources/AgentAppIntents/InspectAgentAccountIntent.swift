// InspectAgentAccountIntent.swift

import AppIntents
import Foundation

/// Explicit cached disclosure; picker resolution and repeated inspection never synchronize the account.
public struct InspectAgentAccountIntent: AppIntent {
    public static let title: LocalizedStringResource = "Inspect Agent Account"
    public static let description = IntentDescription("Inspect cached Agent account funds and their actual freshness without starting synchronization or moving funds.")
    public static let supportedModes: IntentModes = .background
    public static let allowedExecutionTargets: IntentExecutionTargets = .main
    public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Agent Account") public var account: AgentAccountEntity
    @AppDependency(default: AgentAutomationDependency()) private var dependency
    public static var parameterSummary: some ParameterSummary { Summary("Inspect \(\.$account)") }
    public init() {}
    public init(account: AgentAccountEntity) { self.account = account }
    public func perform() async throws -> some IntentResult & ReturnsValue<AgentAccountSnapshot> & ProvidesDialog {
        let value = try await AgentAutomationReader(access: dependency.access).inspect(accountID: account.id)
        return .result(value: value, dialog: IntentDialog(value.inspectionSummary))
    }
}

extension AgentAccountSnapshot {
    /// A bounded description of the same cached facts returned to subsequent shortcut steps.
    /// Rendering never reloads the account, upgrades freshness or infers spendable funds.
    var inspectionSummary: LocalizedStringResource {
        guard let account else { return "Agent account information is unavailable." }
        let readinessDescription: String
        switch readiness {
        case "ready": readinessDescription = String(localized: "ready")
        case "blocked": readinessDescription = String(localized: "blocked")
        default: readinessDescription = String(localized: "unavailable")
        }
        guard balanceAvailable, let amountSatoshis else {
            return "No cached balance is available for this Agent account on \(account.network). Account readiness: \(readinessDescription)."
        }
        let freshness = String(localized: fresh == true ? "fresh" : fresh == false ? "stale" : "unknown")
        let completeness = String(localized: complete == true ? "complete" : complete == false ? "incomplete" : "unknown")
        return "Cached balance: \(amountSatoshis) satoshis on \(account.network). Observation: \(freshness). Coverage: \(completeness). Account readiness: \(readinessDescription)."
    }
}
