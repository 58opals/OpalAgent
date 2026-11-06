import AgentClient
import AgentNativeIPC
import AgentValues
import Foundation
import Testing
@testable import AgentServiceFixture
@testable import AgentServiceCore

enum ServiceFixtureFailure: Error { case deadline, invalidReply, responseLost }
func serviceEventually(_ description: String, _ predicate: () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(8)
    while ContinuousClock.now < deadline {
        if try await predicate() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("\(description)")
    throw ServiceFixtureFailure.deadline
}

/// Assertions inspect the actual typed service result; this adds no operation dispatch or JSON schema.
struct ServiceReply: Sendable {
    let result: CapabilityResult?
    let problem: ServiceProblem?
    var isError: Bool { problem != nil }
    var errorCode: String? { problem?.code.rawValue }
    var wallets: CapabilityPage<WalletSummary>? { if case .listWallets(let v) = result { v } else { nil } }
    var accounts: AccountList? { if case .listAccounts(let v) = result { v } else { nil } }
    var balance: BalanceProjection? { if case .getBalance(let v) = result { v } else { nil } }
    var transactions: AccountPage<TransactionSummary>? { if case .listTransactions(let v) = result { v } else { nil } }
    var utxos: AccountPage<UTXOSummary>? { if case .listUTXOs(let v) = result { v } else { nil } }
    var status: SyncStatusProjection? { if case .getSyncStatus(let v) = result { v } else { nil } }
    var operation: OperationProjection? {
        switch result {
        case .synchronizeAccount(let v): .synchronization(v)
        case .createReceiveRequest(let v): .receive(v)
        case .preparePayment(let v), .submitPayment(let v): .payment(v)
        case .getOperation(let v), .cancelOperation(let v): v
        default: nil
        }
    }
    var payment: PaymentOperation? { if case .payment(let v) = operation { v } else { nil } }
    var receive: ReceiveOperation? { if case .receive(let v) = operation { v } else { nil } }
    var sync: SyncOperation? { if case .synchronization(let v) = operation { v } else { nil } }
    var state: String? {
        switch operation {
        case .payment(let v): v.state.rawValue
        case .receive(let v): v.state.rawValue
        case .synchronization(let v): v.state.rawValue
        case nil: nil
        }
    }
    var operationID: String? { operation?.identity.selector.operationID }
}
func serviceCall(_ client: CapabilityClient, _ call: CapabilityCall) async throws -> ServiceReply {
    do { return ServiceReply(result: try await client.call(call), problem: nil) }
    catch let problem as ServiceProblem { return ServiceReply(result: nil, problem: problem) }
}

/// Drops one already-produced service response. No business inputs or service outcomes are replaced.
actor FixtureNativeTransport: CapabilityTransport {
    private let admission: FixtureClientSession
    private var dropMethod: CapabilityMethod?
    private(set) var didDrop = false
    init(admission: FixtureClientSession, dropping: CapabilityMethod?) {
        self.admission = admission; dropMethod = dropping
    }
    func send(_ request: CapabilityRequest) async throws -> CapabilityResponse {
        let id = UUID()
        let frame = try NativeWire.capabilityRequest(request, requestID: id)
        let reply = await admission.packet(frame)
        let response = try NativeWire.decodeCapabilityResponse(reply, requestID: id)
        if request.call.method == dropMethod {
            dropMethod = nil; didDrop = true
            throw ServiceFixtureFailure.responseLost
        }
        return response
    }
}
final class ServiceSession: Sendable {
    let client: CapabilityClient
    let transport: FixtureNativeTransport
    let admission: FixtureClientSession
    private init(admission: FixtureClientSession, dropping: CapabilityMethod?) {
        self.admission = admission
        transport = FixtureNativeTransport(admission: admission, dropping: dropping)
        client = CapabilityClient(transport: transport)
    }
    static func connect(session: FixtureClientSession, dropping: CapabilityMethod? = nil) -> ServiceSession {
        ServiceSession(admission: session, dropping: dropping)
    }
    func call(_ call: CapabilityCall) async throws -> ServiceReply { try await serviceCall(client, call) }
    func close() async { await admission.close() }
}
func fixtureDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("opal-agent-service-\(UUID().uuidString)")
}
func key(_ index: Int) -> String {
    let suffix = String(index, radix: 16)
    return String(repeating: "0", count: 32 - suffix.count) + suffix
}
func keyed(_ fixture: FixtureRuntime, _ index: Int) throws -> KeyedAccountRequest {
    KeyedAccountRequest(account: fixture.account, requestKey: try RequestKey(key(index)))
}
func selector(_ fixture: FixtureRuntime, _ id: String) throws -> OperationSelector {
    try OperationSelector(account: fixture.account, operationID: id)
}
func payment(_ fixture: FixtureRuntime, _ index: Int) throws -> PreparePaymentRequest {
    try PreparePaymentRequest(account: fixture.account, requestKey: RequestKey(key(index)),
        destinationAddress: FixtureRuntime.destination, amountSatoshis: 10_000)
}
func operation(_ session: ServiceSession, _ fixture: FixtureRuntime, _ id: String) async throws -> ServiceReply {
    try await session.call(.getOperation(.operation(selector(fixture, id))))
}
func waitOperation(_ session: ServiceSession, _ fixture: FixtureRuntime, _ id: String, state: String) async throws -> ServiceReply {
    try await serviceEventually("Expected retained operation \(state)") {
        try await operation(session, fixture, id).state == state
    }
    return try await operation(session, fixture, id)
}
