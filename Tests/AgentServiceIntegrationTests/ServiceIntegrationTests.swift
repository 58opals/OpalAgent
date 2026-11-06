import AgentClient
import AgentValues
import Foundation
import OpalBaseCore
import Testing
@testable import AgentServiceFixture
@testable import AgentServiceCore

private func withServiceFixture(_ scenario: FixtureScenario,
                                 _ body: (FixtureRuntime, ServiceSession) async throws -> Void) async throws {
    let directory = fixtureDirectory()
    let runtime = try await FixtureRuntime.make(directory: directory, scenario: scenario)
    let session = try await ServiceSession.connect(session: runtime.openSession())
    do {
        try await body(runtime, session)
        await session.close()
        await runtime.shutdown()
        try FileManager.default.removeItem(at: directory)
    } catch {
        await session.close()
        await runtime.shutdown()
        try? FileManager.default.removeItem(at: directory)
        throw error
    }
}
private func assertPublicServiceValue(_ reply: ServiceReply) throws {
    let result = try #require(reply.result)
    let encoded = try JSONEncoder().encode(result)
    let forbidden: Set<String> = ["mnemonic", "privateKey", "publicDescriptor", "encryptedMnemonic", "canonicalBytes",
        "unsignedTemplate", "inputPayloads", "credentialDigest", "rawTransaction", "signingPlan"]
    func inspect(_ value: Any) {
        if let fields = value as? [String: Any] {
            #expect(Set(fields.keys).isDisjoint(with: forbidden))
            for child in fields.values { inspect(child) }
        } else if let values = value as? [Any] { for child in values { inspect(child) } }
    }
    inspect(try JSONSerialization.jsonObject(with: encoded))
}

@Test func nativeServiceCapabilitiesReachActualAssemblyBaseAndSQLiteWithoutReadEffects() async throws {
    try await withServiceFixture(.autonomous) { fixture, service in
        let initial = try fixture.reference()
        let queries = fixture.chain.counts
        let keyReads = fixture.keys.reads
        let wallets = try await service.call(.listWallets(PageRequest()))
        #expect(wallets.wallets?.items.count == 1)
        let accounts = try await service.call(.listAccounts(WalletPageRequest(wallet: fixture.account.wallet, page: PageRequest())))
        #expect(accounts.accounts?.page.items.count == 1)
        let missing = try await service.call(.getBalance(fixture.account))
        #expect(missing.isError == true && missing.errorCode == "unavailable")
        let emptyStatus = try await service.call(.getSyncStatus(fixture.account))
        #expect(emptyStatus.status?.observation == nil)
        #expect(try fixture.reference() == initial)
        #expect(fixture.chain.counts == queries && fixture.keys.reads == keyReads)

        let sync = try await service.call(.synchronizeAccount(keyed(fixture, 1)))
        let syncID = try #require(sync.operationID)
        let completed = try await waitOperation(service, fixture, syncID, state: "completed")
        #expect(completed.operation?.effect == .synchronizeAccount)
        #expect(completed.sync?.observation?.fresh == true)
        let balance = try await service.call(.getBalance(fixture.account))
        #expect(balance.balance?.totalSatoshis == 50_000)
        let transactions = try await service.call(.listTransactions(AccountPageRequest(account: fixture.account, page: PageRequest())))
        #expect(transactions.transactions?.page.items.count == 1)
        let utxos = try await service.call(.listUTXOs(AccountPageRequest(account: fixture.account, page: PageRequest())))
        #expect(utxos.utxos?.page.items.count == 1)
        let receive = try await service.call(.createReceiveRequest(keyed(fixture, 2)))
        let receiveID = try #require(receive.operationID)
        let allocated = try await waitOperation(service, fixture, receiveID, state: "allocated")
        let receiveAddress = try #require(allocated.receive?.allocation?.address)
        let network = try #require(OpalBase.Network.Environment(rawValue: fixture.account.wallet.network.rawValue))
        let decodedAddress = try OpalBase.Address(receiveAddress, network: network)
        #expect(decodedAddress.network == network && decodedAddress.format == .standard)
        // Base returns a canonical CashAddr payload; the account supplies its explicit network.
        #expect(try OpalBase.Address(script: decodedAddress.lockingScript, network: network).string == receiveAddress)

        let cancellable = try await service.call(.preparePayment(payment(fixture, 3)))
        let cancelledID = try #require(cancellable.operationID)
        _ = try await waitOperation(service, fixture, cancelledID, state: "prepared")
        let cancelled = try await service.call(.cancelOperation(selector(fixture, cancelledID)))
        #expect(cancelled.state == "closed")
        #expect(cancelled.payment?.terminalReason?.rawValue == "cancelled")
        let prepared = try await service.call(.preparePayment(payment(fixture, 4)))
        let paymentID = try #require(prepared.operationID)
        _ = try await waitOperation(service, fixture, paymentID, state: "prepared")
        _ = try await service.call(.submitPayment(selector(fixture, paymentID)))
        let accepted = try await waitOperation(service, fixture, paymentID, state: "accepted")
        #expect(accepted.payment?.ordinaryAdmissions == 1)
        #expect(fixture.chain.counts.relays == 1)
        let recorded = try #require(try fixture.state().payments.first { $0.id == paymentID })
        #expect(!recorded.canonicalBytes.isEmpty && recorded.ordinaryAdmissions == 1 && recorded.liabilityUnresolved)
        #expect(try fixture.state().gates.contains { $0.liabilityIDs.contains(paymentID) })
        let replay = try await service.call(.submitPayment(selector(fixture, paymentID)))
        #expect(replay.operationID == paymentID)
        let held = try await service.call(.preparePayment(payment(fixture, 5)))
        #expect(held.isError == true && held.errorCode == "accountRestricted")

        let beforeReads = try fixture.reference()
        let beforeEffects = fixture.chain.counts
        let beforeKeys = fixture.keys.reads
        for _ in 0..<3 {
            _ = try await operation(service, fixture, paymentID)
            _ = try await service.call(.getSyncStatus(fixture.account))
        }
        #expect(try fixture.reference() == beforeReads && fixture.chain.counts == beforeEffects && fixture.keys.reads == beforeKeys)
        for reply in [wallets, accounts, completed, balance, transactions, utxos, allocated, cancelled, accepted] {
            try assertPublicServiceValue(reply)
        }
    }
}

@Test func nativeServiceApprovalRemainsOutOfBandAndRevocationPreservesTheHeldTransaction() async throws {
    try await withServiceFixture(.approvalRequired) { fixture, service in
        let prepared = try await service.call(.preparePayment(payment(fixture, 10)))
        let id = try #require(prepared.operationID)
        _ = try await waitOperation(service, fixture, id, state: "prepared")
        _ = try await service.call(.submitPayment(selector(fixture, id)))
        _ = try await waitOperation(service, fixture, id, state: "pendingApproval")
        #expect(fixture.chain.counts.relays == 0)
        let selector = try OperationSelector(account: fixture.account, operationID: id)
        guard case .reviewPreview(let review) = try await fixture.ownerClient.call(.reviewPreview(selector)) else {
            throw ServiceFixtureFailure.invalidReply
        }
        _ = try await fixture.ownerClient.call(.approveExactPayment(review))
        _ = try await waitOperation(service, fixture, id, state: "accepted")
        let before = try #require(try fixture.state().payments.first { $0.id == id })
        #expect(before.ordinaryAdmissions == 1 && fixture.chain.counts.relays == 1)
        _ = try await fixture.ownerClient.call(.revokeGrant(fixture.grant))
        let revokedReference = try fixture.reference()
        let revokedEffects = fixture.chain.counts
        let revokedKeyReads = fixture.keys.reads
        let denied = try await operation(service, fixture, id)
        #expect(denied.isError == true && denied.errorCode == "unavailable")
        let deniedEffect = try await service.call(.createReceiveRequest(keyed(fixture, 12)))
        #expect(deniedEffect.isError == true && deniedEffect.errorCode == "unavailable")
        await #expect(throws: AuthorizationFailure.revoked) { try await fixture.openSession() }
        #expect(try fixture.reference() == revokedReference && fixture.chain.counts == revokedEffects && fixture.keys.reads == revokedKeyReads)
        let after = try #require(try fixture.state().payments.first { $0.id == id })
        #expect(after.canonicalBytes == before.canonicalBytes && after.attempts == before.attempts && after.liabilityUnresolved)
        #expect(try fixture.state().gates.contains { $0.liabilityIDs.contains(id) })
        #expect(fixture.chain.counts.relays == 1)
    }
}

@Test func nativeServiceLostReceiveReplyReconnectsToOneRetainedAllocation() async throws {
    let directory = fixtureDirectory()
    let fixture = try await FixtureRuntime.make(directory: directory, scenario: .autonomous)
    let first = try await ServiceSession.connect(session: fixture.openSession(), dropping: .createReceiveRequest)
    let dropped = Task { try await first.call(.createReceiveRequest(keyed(fixture, 20))) }
    do {
        let drop = first.transport
        try await serviceEventually("The already-produced service response must be dropped") { await drop.didDrop }
        try await serviceEventually("The lost receive request must retain its completed allocation") {
            let state = try fixture.state()
            guard let request = state.requests.first(where: { $0.method == "create_receive_request" && $0.key == key(20) }) else { return false }
            return try accountOperationSnapshot(request, in: state).state == .allocated
        }
        let retained = try fixture.state()
        let request = try #require(retained.requests.first { $0.method == "create_receive_request" && $0.key == key(20) })
        let boundAccount = try accountOperationRequest(request)
        let retainedAllocation = try JSONDecoder().decode(ReceiveAllocation.self, from: request.result)
        #expect(boundAccount.accountID == fixture.account.accountID && boundAccount.network == fixture.account.wallet.network.rawValue && boundAccount.requestKey == key(20))
        #expect(request.originGrantID == fixture.grantID && retainedAllocation.operationID == request.id)
        #expect(retainedAllocation.accountID == fixture.account.accountID && retainedAllocation.network == fixture.account.wallet.network.rawValue)
        // The produced response was lost; closing the channel retires its service connection.
        await #expect(throws: (any Error).self) { try await dropped.value }
        await first.close()
        #expect(!first.admission.connection.isActive)
        let retiredReference = try fixture.reference()
        let retiredEffects = fixture.chain.counts
        let retiredKeyReads = fixture.keys.reads
        await #expect(throws: ServiceProblem(.unavailable)) {
            try await first.admission.client.call(.listWallets(try PageRequest()))
        }
        await #expect(throws: ServiceProblem(.unavailable)) {
            try await first.admission.client.call(.createReceiveRequest(try KeyedAccountRequest(
                account: fixture.account, requestKey: RequestKey(key(21)))))
        }
        #expect(try fixture.reference() == retiredReference && fixture.chain.counts == retiredEffects && fixture.keys.reads == retiredKeyReads)
        let second = try await ServiceSession.connect(session: fixture.openSession())
        do {
            #expect(second.admission.connection !== first.admission.connection && second.admission.connection.isActive)
            let reference = try fixture.reference()
            let effects = fixture.chain.counts
            let keyReads = fixture.keys.reads
            let lookup = try await second.call(.getOperation(.request(account: fixture.account, effect: .createReceiveRequest, key: RequestKey(key(20)))))
            let id = try #require(lookup.operationID)
            let allocation = try await waitOperation(second, fixture, id, state: "allocated")
            #expect(id == request.id && allocation.operationID == id)
            let identity = try #require(allocation.operation?.identity)
            #expect(identity.requestKey == (try RequestKey(key(20))))
            #expect(identity.selector.account == fixture.account)
            #expect(allocation.receive?.allocation == ReceiveAllocationProjection(address: retainedAllocation.address, index: UInt32(retainedAllocation.index)))
            let replay = try await second.call(.createReceiveRequest(keyed(fixture, 20)))
            #expect(replay.operation?.identity == allocation.operation?.identity && replay.receive?.allocation == allocation.receive?.allocation)
            #expect(try fixture.reference() == reference && fixture.chain.counts == effects && fixture.keys.reads == keyReads)
            let state = try fixture.state()
            #expect(state.requests.filter { $0.method == "create_receive_request" }.count == 1)
            #expect(state.requests == retained.requests && state.allocations == retained.allocations)
            #expect(state.allocations.first { $0.branch == "receiving" }?.issuedIndices == [0])
            #expect(fixture.chain.counts.relays == 0)
            await second.close()
        } catch { await second.close(); throw error }
        await fixture.shutdown()
        try FileManager.default.removeItem(at: directory)
    } catch {
        await first.close()
        _ = await dropped.result
        await fixture.shutdown()
        try? FileManager.default.removeItem(at: directory)
        throw error
    }
}

@Test func nativeServiceForeignLookupAndStaleSnapshotCannotAuthorizeAnotherEffect() async throws {
    try await withServiceFixture(.uncertain) { fixture, service in
        let prepared = try await service.call(.preparePayment(payment(fixture, 30)))
        let id = try #require(prepared.operationID)
        _ = try await waitOperation(service, fixture, id, state: "prepared")
        _ = try await service.call(.submitPayment(selector(fixture, id)))
        let uncertain = try await waitOperation(service, fixture, id, state: "uncertain")
        #expect(uncertain.payment?.ordinaryAdmissions == 1)
        let foreign = try await ServiceSession.connect(session: fixture.openForeignSession())
        do {
            let unavailable = try await operation(foreign, fixture, id)
            #expect(unavailable.isError == true && unavailable.errorCode == "unavailable")
            let byKey = try await foreign.call(.getOperation(.request(account: fixture.account, effect: .preparePayment, key: RequestKey(key(30)))))
            #expect(byKey.isError == true && byKey.errorCode == "unavailable")
            await foreign.close()
        } catch { await foreign.close(); throw error }
        let retained = try #require(try fixture.state().payments.first { $0.id == id })
        fixture.chain.setFresh(false)
        let sync = try await service.call(.synchronizeAccount(keyed(fixture, 31)))
        let syncID = try #require(sync.operationID)
        _ = try await waitOperation(service, fixture, syncID, state: "closed")
        let beforeReads = try fixture.reference()
        let beforeReadEffects = fixture.chain.counts
        let beforeReadKeys = fixture.keys.reads
        let status = try await service.call(.getSyncStatus(fixture.account))
        // Preparation's internal refresh does not create a cached public snapshot. The failed
        // explicit sync leaves a provenance-empty placeholder, never a fabricated observation.
        #expect(status.status?.observation == nil)
        let readiness = try #require(status.status?.readiness)
        #expect(readiness.state == .blocked)
        #expect(readiness.blockers.contains(.staleSnapshot) && readiness.blockers.contains(.accountRestricted))
        let missingBalance = try await service.call(.getBalance(fixture.account))
        #expect(missingBalance.isError == true && missingBalance.errorCode == "unavailable")
        #expect(try fixture.reference() == beforeReads && fixture.chain.counts == beforeReadEffects && fixture.keys.reads == beforeReadKeys)
        let held = try await service.call(.preparePayment(payment(fixture, 32)))
        #expect(held.isError == true && held.errorCode == "accountRestricted")
        _ = try await service.call(.submitPayment(selector(fixture, id)))
        let current = try #require(try fixture.state().payments.first { $0.id == id })
        #expect(current.canonicalBytes == retained.canonicalBytes && current.ordinaryAdmissions == 1 && current.liabilityUnresolved)
        #expect(try fixture.state().gates.contains { $0.liabilityIDs.contains(id) })
        #expect(fixture.chain.counts.relays == 1)
    }
}

@Test func syntheticFixtureRefusesExistingStateAndKeepsItsTraceAllowlisted() async throws {
    let directory = fixtureDirectory()
    let trace = directory.appendingPathComponent("assertions.jsonl")
    let fixture = try await FixtureRuntime.make(directory: directory, scenario: .missingSnapshot, tracePath: trace)
    do {
        await #expect(throws: FixtureFailure.invalidArguments) {
            try await FixtureRuntime.make(directory: directory, scenario: .autonomous)
        }
        let service = try await ServiceSession.connect(session: fixture.openSession())
        _ = try await service.call(.listWallets(PageRequest()))
        await service.close()
        await fixture.shutdown()
        let events = try String(contentsOf: trace, encoding: .utf8).split(separator: "\n")
        #expect(!events.isEmpty)
        for line in events {
            let fields = try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            #expect(Set(fields.keys).isSubset(of: ["event", "method", "status", "relayCount"]))
            #expect(["fixture-ready", "capability-call", "fixture-stop"].contains(fields["event"] as? String ?? ""))
        }
        try FileManager.default.removeItem(at: directory)
    } catch {
        await fixture.shutdown()
        try? FileManager.default.removeItem(at: directory)
        throw error
    }
}
