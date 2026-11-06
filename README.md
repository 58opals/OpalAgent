# OpalAgent

OpalAgent is a pure Swift Bitcoin Cash wallet service for Apple-native automation. The package supplies App Intents actions and entities over its typed capability client. The service owns its seed, accounts, policy, credentials and operation history independently of personal Wallet funds. Wallet supplies owner controls and the Mac application host.

The package has no MCP server, adapter or bridge executable. Its native Apple client reaches the same service authority directly.

## Implementation boundary

The internal durable BCH engine includes encrypted fixed-profile seed recovery, an actual SQLite journal, scoped authorization, bounded receive allocation, synchronization, exact-payment approval, immutable transaction submission and restricted recovery. Keys, continuity anchors, peer authentication, chain views and relay are injected. `AgentService` still reports unavailable: it does not register a service, open live Keychain/storage or construct a live wallet runtime. No production deployment or custody provider is supplied.

Explicit owner-authorized new-wallet composition can add and verify one wrapping key and initialize restricted custody without grants. Startup and recovery never provision keys. `DurableWalletStore` distinguishes fresh initialization from same-store reopening; reopening cannot create storage or select a replacement key. The service owns one writer and preserves continuity, request identities and uncertain-payment liabilities through restart.

`ServiceAssembly` connects owner controls and Apple capability dispatch under one terminal lifecycle. Admission opens only after the required endpoints activate. Shutdown retires runtime handles and drains admitted calls and retained effects before releasing the writer. A reopened assembly rejects prior runtime handles. Native requests use the bounded `NativeWire` decoder and shared service-frame dispatcher; decoding supplies no authority. Owner consent and the separate sensitive-data channel remain required.

## Package

Requires macOS 27.2 or later, Xcode 27 and Swift tools 6.4 in Swift 6 language mode. Selecting a newer SDK does not itself change the deployment minimum. See [Toolchain selection and updates](Documentation/Toolchains.md).

| Product | Purpose |
| --- | --- |
| `AgentValues` | Typed capability and owner-control values without an engine, storage or framework dependency. |
| `AgentClient` | Injected clients and unavailable-by-default native transport construction. |
| `AgentAppIntents` | Mac Apple action/entity/query adapters; host dependencies must be explicitly registered. |
| `AgentService` | Sole intended shipping executable; linked to the internal core, currently unavailable. |
| `StoreLockProbe` | Development-only competing-process lock probe; excluded from distribution. |
| `AgentServiceFixture` | Debug-only disposable native-service composition; excluded from distribution and unavailable in Release. |

`AgentServiceCore` has no public library product. It uses public `OpalBaseCore` and system SQLite through `CSQLite`. The public client and Apple adapters cannot import the private engine through a package product. `AgentAppIntents` depends only on client/value contracts and Apple frameworks.

[Package.swift](Package.swift) declares exact public OpalBase and OpalDiagnostics revisions; [Package.resolved](Package.resolved) records the full graph. The five resolved first-party packages remain OpalBase, OpalCrypto, OpalDiagnostics, OpalFusion and SwiftFulcrum.

## Build and test

Run from the package root:

```sh
scripts/validate.sh
scripts/validate.sh focused AuthorizationTests
scripts/validate.sh assurance
```

The default `develop` lane covers client, native-wire, App Intents and authorization contracts. It is focused feedback, not complete engine/process/recovery evidence. `focused` accepts a literal substring of a discovered test identifier and rejects empty/no-match selections. `assurance` runs the complete serial offline suite. Leading `--list` discovers the selected tests without executing them.

Discovery compiles tests and executable fixtures against the tracked lock; selected execution reuses those products within that invocation. The script rejects dependency-lock changes and zero executed tests. Set absolute `OPAL_VALIDATION_SCRATCH_PATH` for a fresh external build lane; the default is `.build/validation`. After a toolchain/SDK/component change, use the [toolchain validation procedure](Documentation/Toolchains.md) and retain earlier evidence under its original inputs.

Named Release products can be built in that same selected lane:

```sh
xcrun swift build --scratch-path /absolute/fresh/build-lane --force-resolved-versions --jobs 2 -c release --product AgentService
xcrun swift build --scratch-path /absolute/fresh/build-lane --force-resolved-versions --jobs 2 -c release --product AgentServiceFixture
```

The development fixture uses published, permanently disposable vectors, actual SQLite and injected Security-style items, peers, consent, public-chain data and relay. Its bounded test control channel carries the existing native service frames; it is not a shipping transport. The process suite preserves receive replay, unsubmitted invalidation, exact ambiguous-payment identity/bytes/liability, restart and writer ownership during actual drainage. MCP negotiation, tool-schema and stdio protocol tests have been removed with their behavior owner.

Process tests locate `AgentServiceFixture` beside the test bundle. An optional explicit `OPAL_AGENT_SERVICE_FIXTURE_EXECUTABLE` requires the matching `OPAL_AGENT_SERVICE_FIXTURE_SHA256`; partial or mismatched bindings fail before launch. Test namespaces are disposable and capability-bound. Release refuses fixture execution. These checks establish no live Keychain, signed-XPC, installed-service or Apple system invocation.

## MCP retirement and compatibility

New integration requests use the Apple profile. Native deployment has only separate owner and Apple endpoints; there is no MCP admission path. MCP credentials cannot authenticate, enroll or rotate into Apple authority. A retained MCP-origin payment cannot gain another automatic signing or relay admission; passive reconciliation and explicit owner recovery remain available under their existing checks.

The serialized `mcp` value and absent-profile decoding remain solely to preserve historical grant bytes and complete-state commitments. Existing records, receipts and liabilities are not deleted or rewritten. Owner inspection/recovery remains separate from integration access. Retained state-format compatibility does not provide a callable MCP interface or a guarantee that old bridge/client artifacts can connect. Adopt matching native client/service artifacts; the former bridge product and MCP public API are removed.

## Diagnostics and custody

Diagnostics are silent by default. The service selects its finite Agent categories with buffering and routing disabled; embedding hosts own capture configuration. Events contain closed public classifications and fresh local trace tokens, never secrets, retained identifiers, amounts, payloads, endpoints or arbitrary error descriptions. See [Architecture](Documentation/Architecture.md#diagnostic-observations).

Only the service opens Agent storage and holds signing authority. Autonomous grants cover their named accounts, including later deposits, until expiry or revocation. Optional approval remains service-enforced; no budget policy is implied. Uncertain submission retains exact bytes and spending restrictions. Recovery disables copied authority and preserves liabilities; missing history cannot prove non-submission. A local writer lock cannot fence a copied seed or another device.

No installed or unattended service availability is supplied. No keep-awake behavior, analytics or tracking is included. [Architecture](Documentation/Architecture.md) describes implemented contracts; [Deployment](Documentation/Deployment.md) describes current runtime prerequisites and limits. The product is not qualified for funding or production autonomy.
