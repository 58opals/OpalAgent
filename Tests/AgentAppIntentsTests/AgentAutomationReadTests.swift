// AgentAutomationReadTests.swift

@testable import AgentAppIntents
import AgentClient
import AgentValues
import Foundation
import Testing

private let readWallet = try! WalletScope(walletID: "automation-wallet", network: .mainnet)
private let readScope = try! AccountScope(wallet: readWallet, accountID: "authorized-account")
private let readObservation = SnapshotObservation(providerID: "provider", viewID: "view", chainTip: "tip", sequence: 8,
                                                  observedAt: 100, generation: 2, fresh: false, complete: true)

private func readBinding(scopes: [IntegrationScope] = [.read]) throws -> AgentAutomationBinding {
    try AgentAutomationBinding(wallet: readWallet, integrationID: "automation-integration", grantID: "automation-grant",
        walletGeneration: 2, credentialGeneration: 1, accountIDs: [readScope.accountID], scopes: scopes)
}

private actor ReadAccess: AgentAutomationAccess {
    let binding: AgentAutomationBinding
    let transport: ReadTransport
    private(set) var opened = 0
    private var unlocked = true
    private var invalid = false
    private var holdUnlockCheck = false
    private var unlockCheckHeld = false
    private var unlockContinuation: CheckedContinuation<Void, Never>?
    init(transport: ReadTransport, scopes: [IntegrationScope] = [.read]) throws {
        self.transport = transport; self.binding = try readBinding(scopes: scopes)
    }
    func isKnownUnlocked() async -> Bool {
        let result = unlocked
        if holdUnlockCheck {
            holdUnlockCheck = false; unlockCheckHeld = true
            await withCheckedContinuation { unlockContinuation = $0 }
        }
        return result
    }
    func openSession() async throws -> AgentAutomationSession {
        opened += 1
        return AgentAutomationSession(binding: binding, client: CapabilityClient(transport: transport))
    }
    func validate(binding: AgentAutomationBinding) async throws {
        guard unlocked else { throw AgentAutomationFailure.locked }
        guard binding == self.binding, !invalid else { throw AgentAutomationFailure.staleContext }
    }
    func holdNextUnlockCheck() { holdUnlockCheck = true }
    func waitUntilUnlockCheckHeld() async throws {
        let clock = ContinuousClock(); let deadline = clock.now.advanced(by: .seconds(5))
        while !unlockCheckHeld && clock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
        try #require(unlockCheckHeld)
    }
    func releaseUnlockCheck() { holdUnlockCheck = false; unlockContinuation?.resume(); unlockContinuation = nil }
    func lock() { unlocked = false }
    func revoke() { invalid = true }
}

private actor ReadTransport: CapabilityTransport {
    enum Mismatch: Sendable, Equatable { case none, wallet, account, duplicate }
    enum Inconsistency: Sendable { case none, changedStatus, balanceObservation, balanceReadiness }
    let observation: SnapshotObservation?
    let inconsistency: Inconsistency
    let amount: Int64
    let mismatch: Mismatch
    let nextCursor: String?
    let holdBalance: Bool
    private(set) var methods: [CapabilityMethod] = []
    private var held = false
    private var released = false
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    init(observation: SnapshotObservation? = readObservation, mismatch: Mismatch = .none,
         nextCursor: String? = nil, holdBalance: Bool = false,
         inconsistency: Inconsistency = .none, amount: Int64 = 191) {
        self.observation = observation; self.mismatch = mismatch; self.nextCursor = nextCursor; self.holdBalance = holdBalance
        self.inconsistency = inconsistency; self.amount = amount
    }
    func send(_ request: CapabilityRequest) async throws -> CapabilityResponse {
        methods.append(request.call.method)
        let result: CapabilityResult
        switch request.call {
        case .listAccounts(let value):
            #expect(value.page.limit == 40 && value.page.cursor == nil)
            let wallet = mismatch == .wallet ? try WalletScope(walletID: "foreign-wallet", network: .mainnet) : readWallet
            let account = mismatch == .account ? try AccountScope(wallet: wallet, accountID: "other-account") :
                try AccountScope(wallet: wallet, accountID: readScope.accountID)
            let item = AccountSummary(scope: account)
            result = .listAccounts(AccountList(wallet: wallet,
                page: CapabilityPage(items: mismatch == .duplicate ? [item, item] : [item], nextCursor: nextCursor)))
        case .getSyncStatus(let account):
            let observation = inconsistency == .changedStatus && methods.filter({ $0 == .getSyncStatus }).count == 2 ? nil : self.observation
            result = .getSyncStatus(SyncStatusProjection(account: account, observation: observation,
                readiness: observation == nil ? .unavailable : .init(state: .blocked, blockers: [.staleEvidence])))
        case .getBalance(let account):
            if holdBalance && !released { held = true; await withCheckedContinuation { releaseContinuation = $0 } }
            var observed = try #require(observation)
            if inconsistency == .balanceObservation {
                observed = SnapshotObservation(providerID: observed.providerID, viewID: "changed-view", chainTip: observed.chainTip,
                    sequence: observed.sequence, observedAt: observed.observedAt, generation: observed.generation,
                    fresh: observed.fresh, complete: observed.complete)
            }
            result = .getBalance(BalanceProjection(account: account, totalSatoshis: amount, observation: observed,
                readiness: inconsistency == .balanceReadiness ? .unavailable : .init(state: .blocked, blockers: [.staleEvidence])))
        default:
            Issue.record("An observational adapter attempted an effect or unrelated read.")
            throw ClientFailure.unavailable
        }
        return CapabilityResponse(result: result)
    }
    func waitUntilHeld() async throws {
        let clock = ContinuousClock(); let deadline = clock.now.advanced(by: .seconds(5))
        while !held && clock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
        try #require(held)
    }
    func release() { released = true; releaseContinuation?.resume(); releaseContinuation = nil }
}

@Test func unavailableAutomationHasNoImplicitNativeFallback() async {
    let reader = AgentAutomationReader()
    await #expect(throws: AgentAutomationFailure.locked) { try await reader.accounts() }
}

@Test func neutralAccountResolutionUsesOneBoundedPageAndNoFinancialRead() async throws {
    let transport = ReadTransport(nextCursor: "next-page")
    let access = try ReadAccess(transport: transport)
    let reader = AgentAutomationReader(access: access)
    let accounts = try await reader.accounts()
    let account = try #require(accounts.first)
    #expect(accounts.count == 1 && account.network == "mainnet" && account.id.count == 64)
    #expect(account.id != readScope.accountID && !account.id.contains("automation"))
    let resolved = try await reader.accounts(identifiers: [account.id])
    #expect(resolved == accounts)
    #expect(try await reader.accounts(identifiers: [String(repeating: "f", count: 64)]).isEmpty)
    let methods = await transport.methods
    #expect(methods == [.listAccounts, .listAccounts, .listAccounts])
}

@Test(arguments: [Int64(0), 191, 2_100_000_000_000_000])
func cachedInspectionPreservesExactSatoshisAndStaleEvidenceWithoutSync(amount: Int64) async throws {
    let transport = ReadTransport(amount: amount); let access = try ReadAccess(transport: transport)
    let reader = AgentAutomationReader(access: access)
    let accounts = try await reader.accounts()
    let account = try #require(accounts.first)
    let result = try await reader.inspect(accountID: account.id)
    #expect(result.account?.id == account.id && result.amountSatoshis == Int(exactly: amount) && result.balanceAvailable)
    #expect(result.fresh == false && result.complete == true && result.observedAt == 100 && result.chainTip == "tip")
    #expect(result.readiness == "blocked" && result.blockers == ["staleEvidence"])
    #expect(result.id.count == 64 && result.id != account.id)
    let summary = String(localized: result.inspectionSummary)
    #expect(summary.filter(\.isNumber) == String(amount) && summary.contains("mainnet") && summary.contains("stale"))
    #expect(summary.contains("complete") && summary.contains("blocked") && !summary.contains("spendable"))
    let methods = await transport.methods
    #expect(methods == [.listAccounts, .listAccounts, .getSyncStatus, .getBalance, .getSyncStatus])
}

@Test func absentObservationRemainsAbsentAndDoesNotLoadBalance() async throws {
    let transport = ReadTransport(observation: nil); let access = try ReadAccess(transport: transport)
    let reader = AgentAutomationReader(access: access)
    let accounts = try await reader.accounts()
    let account = try #require(accounts.first)
    let result = try await reader.inspect(accountID: account.id)
    #expect(!result.balanceAvailable && result.amountSatoshis == nil && result.fresh == nil && result.complete == nil)
    #expect(result.observedAt == nil && result.chainTip == nil && result.readiness == "unavailable")
    let summary = String(localized: result.inspectionSummary)
    #expect(summary.contains("No cached balance") && summary.contains("mainnet") && summary.contains("unavailable"))
    #expect(!summary.contains("0 satoshis"))
    let methods = await transport.methods
    #expect(methods == [.listAccounts, .listAccounts, .getSyncStatus])
}

@Test(arguments: [ReadTransport.Mismatch.wallet, .account, .duplicate])
private func foreignOrDuplicateServiceAccountsCannotEscapeTheEnrollment(_ mismatch: ReadTransport.Mismatch) async throws {
    let transport = ReadTransport(mismatch: mismatch); let access = try ReadAccess(transport: transport)
    let reader = AgentAutomationReader(access: access)
    if mismatch == .account {
        await #expect(throws: AgentAutomationFailure.invalidResponse) { try await reader.accounts() }
    } else {
        await #expect(throws: CapabilityFailure.invalidResponse) { try await reader.accounts() }
    }
    let methods = await transport.methods
    #expect(methods == [.listAccounts])
}

private enum ReadInvalidation: Sendable, Equatable { case lock, revoke }
@Test(arguments: [ReadInvalidation.lock, .revoke])
private func lockOrRevocationAfterSuspensionPreventsFinancialDisclosure(_ invalidation: ReadInvalidation) async throws {
    let transport = ReadTransport(holdBalance: true); let access = try ReadAccess(transport: transport)
    let reader = AgentAutomationReader(access: access)
    let accounts = try await reader.accounts()
    let account = try #require(accounts.first)
    let operation = Task { try await reader.inspect(accountID: account.id) }
    do {
        try await transport.waitUntilHeld()
        if invalidation == .lock { await access.lock() } else { await access.revoke() }
        await transport.release()
        let expected: AgentAutomationFailure = invalidation == .lock ? .locked : .staleContext
        await #expect(throws: expected) { try await operation.value }
    } catch {
        await transport.release(); _ = await operation.result; throw error
    }
}

@Test func revocationDuringTheUnlockedCheckIsCaughtByTheFinalSerializedGuard() async throws {
    let transport = ReadTransport(holdBalance: true); let access = try ReadAccess(transport: transport)
    let reader = AgentAutomationReader(access: access)
    let accounts = try await reader.accounts()
    let account = try #require(accounts.first)
    let operation = Task { try await reader.inspect(accountID: account.id) }
    do {
        try await transport.waitUntilHeld()
        await access.holdNextUnlockCheck()
        await transport.release()
        try await access.waitUntilUnlockCheckHeld()
        await access.revoke()
        await access.releaseUnlockCheck()
        await #expect(throws: AgentAutomationFailure.staleContext) { try await operation.value }
    } catch {
        await transport.release(); await access.releaseUnlockCheck()
        _ = await operation.result; throw error
    }
}

private enum CancelledRead: String, CaseIterable, Sendable { case inspection, balance }

@Test(arguments: CancelledRead.allCases)
private func cancellationDuringFinalUnlockCheckPreventsFinancialDisclosure(_ read: CancelledRead) async throws {
    let transport = ReadTransport(holdBalance: true)
    let access = try ReadAccess(transport: transport)
    let reader = AgentAutomationReader(access: access)
    let account = try #require(try await reader.accounts().first)
    let operation = Task {
        switch read {
        case .inspection: _ = try await reader.inspect(accountID: account.id)
        case .balance: _ = try await AgentAutomationAdapter(access: access).balance(accountID: account.id)
        }
    }
    do {
        try await transport.waitUntilHeld()
        await access.holdNextUnlockCheck()
        await transport.release()
        try await access.waitUntilUnlockCheckHeld()
        operation.cancel()
        await access.releaseUnlockCheck()
        await #expect(throws: CancellationError.self) { try await operation.value }
    } catch {
        operation.cancel()
        await transport.release()
        await access.releaseUnlockCheck()
        _ = await operation.result
        throw error
    }
}

@Test func lockedQueryFailsBeforeCredentialSessionAndEmptySnapshotQueryDisclosesNothing() async throws {
    let transport = ReadTransport(); let access = try ReadAccess(transport: transport)
    await access.lock()
    await #expect(throws: AgentAutomationFailure.locked) { try await AgentAutomationReader(access: access).accounts() }
    let opened = await access.opened; let methods = await transport.methods
    #expect(opened == 0 && methods.isEmpty)
    let empty = AgentAccountSnapshot()
    #expect(empty.account == nil && !empty.balanceAvailable && empty.amountSatoshis == nil)
    #expect(empty.fresh == nil && empty.complete == nil && empty.observedAt == nil && empty.chainTip == nil)
    #expect(empty.readiness == "unavailable" && empty.blockers.isEmpty)
    #expect(try await AgentAccountSnapshotQuery().entities(for: ["unknown"]).isEmpty)
    #expect(try await AgentAccountSnapshotQuery().suggestedEntities().isEmpty)
}

@Test func decodedEnrollmentContextCannotBypassBindingValidation() throws {
    let original = try JSONEncoder().encode(readBinding())
    var fields = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
    fields["walletGeneration"] = 0
    let invalid = try JSONSerialization.data(withJSONObject: fields)
    #expect(throws: AgentAutomationFailure.invalidReference) { try JSONDecoder().decode(AgentAutomationBinding.self, from: invalid) }
    fields["walletGeneration"] = 2; fields["owner"] = true
    let elevated = try JSONSerialization.data(withJSONObject: fields)
    #expect(throws: AgentAutomationFailure.invalidReference) { try JSONDecoder().decode(AgentAutomationBinding.self, from: elevated) }
}

@Test(arguments: [ReadTransport.Inconsistency.changedStatus, .balanceObservation, .balanceReadiness])
private func inconsistentInspectionNeverReturnsMixedFinancialFacts(_ inconsistency: ReadTransport.Inconsistency) async throws {
    let transport = ReadTransport(inconsistency: inconsistency)
    let reader = AgentAutomationReader(access: try ReadAccess(transport: transport))
    let account = try #require(try await reader.accounts().first)
    await #expect(throws: AgentAutomationFailure.staleContext) { try await reader.inspect(accountID: account.id) }
    #expect(await transport.methods == [.listAccounts, .listAccounts, .getSyncStatus, .getBalance, .getSyncStatus])
}

@Test func inspectionAndAccountResolutionRequireReadScopeBeforeCapabilityCalls() async throws {
    let transport = ReadTransport()
    let reader = AgentAutomationReader(access: try ReadAccess(transport: transport, scopes: [.receive]))
    await #expect(throws: AgentAutomationFailure.scopeDenied) { try await reader.accounts() }
    await #expect(throws: AgentAutomationFailure.scopeDenied) { try await reader.inspect(accountID: "untrusted-account") }
    #expect(await transport.methods.isEmpty)
}

@Test func freshIncompleteInspectionDoesNotClaimCompleteOrSpendableFunds() async throws {
    let observation = SnapshotObservation(providerID: "provider", viewID: "view", chainTip: "tip", sequence: 9,
        observedAt: 101, generation: 2, fresh: true, complete: false)
    let transport = ReadTransport(observation: observation)
    let reader = AgentAutomationReader(access: try ReadAccess(transport: transport))
    let account = try #require(try await reader.accounts().first)
    let result = try await reader.inspect(accountID: account.id)
    let summary = String(localized: result.inspectionSummary)
    #expect(result.amountSatoshis == 191 && result.fresh == true && result.complete == false)
    #expect(summary.contains("fresh") && summary.contains("incomplete") && summary.contains("blocked"))
    #expect(!summary.contains("spendable"))
}

@Test func unknownAccountCannotFallBackToTheFirstAuthorizedAccount() async throws {
    let transport = ReadTransport()
    let reader = AgentAutomationReader(access: try ReadAccess(transport: transport))
    await #expect(throws: AgentAutomationFailure.invalidReference) {
        try await reader.inspect(accountID: String(repeating: "f", count: 64))
    }
    #expect(await transport.methods == [.listAccounts])
}
