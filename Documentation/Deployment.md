# Runtime and deployment requirements

The minimum deployment target is macOS 27.2.

`AgentService` is the package's service executable. Its current startup reports unavailable and exits without registering a service, opening live Keychain or wallet storage, or constructing a live wallet runtime. The package supplies no installer, LaunchAgent property list, provisioning profile, production entitlement file or qualified production deployment provider. Source composition and synthetic tests do not establish an installed service or production custody.

## Artifact boundary

`AgentService` links the internal service core. `AgentServiceCore` has no public library product. `StoreLockProbe`, `AgentServiceFixture`, test executables and fixtures are development artifacts and are excluded from distribution. The service fixture is usable only in Debug; its Release entry also reports unavailable.

Build the named service product against the tracked dependency lock using the [build instructions](../README.md#build-and-test). Its transitive dependencies include resource bundles; a consumer must retain the resources required by the actual built artifact. Executable names or package resolution alone do not establish a complete, relocatable payload. Clients and service must use compatible native protocol and product versions.

## Reciprocal peer verification

Native transport construction requires an explicit trusted `NativeDeploymentProvider`. It supplies the exact service and Wallet identities, distinct owner and Apple integration Mach-service names, and qualified deployment prerequisites. No production provider is included; the ordinary client default returns unavailable rather than choosing a socket, plaintext or permissive fallback.

Client connections configure the exact service code-signing requirement before activation. Role-specific service listeners configure Wallet's exact requirement, check same-user peer evidence and expose only their selected interface. Team-only matching, executable paths, labels, wire roles and entity identifiers supply no authority. There is no MCP endpoint or bridge peer in the deployment policy.

| Channel | Additional authority |
| --- | --- |
| Owner | Connection-bound owner identity; protected commands also require fresh purpose-, context- and nonce-bound human consent. |
| Apple integration | Separate current Apple-profile credential and scoped integration session; no owner selectors or consent callback. |

Before sending an integration credential, the client checks the deployment prerequisites and validates a correlated hello for the selected channel, a UUID-shaped connection identifier and same-user evidence. Authentication acknowledges that exact greeting under a fresh correlation identifier. Retired cached connections require fresh qualification and authentication; obsolete initialization cannot replace or clear a successor. These checks do not promise physical connection liveness after their return.

## Keychain and storage boundary

Only the service owns its wrapping key, continuity anchor and dedicated wallet database. Owner controls and Apple adapters use clients and have no direct key/database access or storage fallback. The Apple integration credential is distinct from service custody; it does not grant access to the service's Keychain items.

The internal Keychain adapters require an explicit exact access group. Their item policy selects Data Protection Keychain, non-synchronizing `AfterFirstUnlockThisDeviceOnly` storage and noninteractive requests. `KeychainItemOperations` separates native Security calls from injectable test operations. Shipping startup does not construct these adapters. A no-match result does not prove physical key loss or entitlement eligibility; inaccessible, malformed or ambiguous results refuse without key regeneration or anchor deletion.

Explicit new-wallet composition checks fresh storage and owner consent, commits and verifies its initial recovery marker, and then adds and reads back the exact wrapping key before using it. Duplicate or ambiguous creation preserves evidence. Initialization produces restricted custody with no integration grants. Startup and recovery do not provision keys.

`DurableWalletStore` owns one same-store writer lease, SQLite journal and continuity coordinator. Reopening requires the existing root, lock inode, locator, schema, matching independent anchor and available existing key. Missing or inconsistent evidence never selects fresh initialization, a replacement namespace or another key. The locator is nonsecret consistency metadata, not authority. The service-selected root remains trusted composition input.

## Lifecycle and recovery limits

The internal `ServiceAssembly` constructs owner and Apple endpoint handlers over one authority. Admission opens only after all required hosts activate. Partial startup closes admission and invalidates constructed hosts. Shutdown retires connection handles and owner proof contexts, drains admitted calls and retained effect work, and then releases the writer. An uncooperative boundary leaves drainage pending. A reopened assembly preserves durable identity and rejects prior runtime handles.

The shared bounded native-frame dispatcher performs decoding and response mapping; it does not authenticate a peer or grant authority. Role, credential, scope, consent, continuity and final-disclosure checks remain with their existing owners. Synthetic frame and lifecycle tests do not exercise real signatures, physical NSXPC failure ordering, kernel identity enforcement or installed lifecycle.

## Restoration and migration limits

Recovery preserves retained request identities, transaction bytes, independent proof references and unresolved liabilities. Missing journal coverage cannot prove that a payment was never handed off. Seed recovery can recover keys and discoverable funds under the fixed derivation profile; it cannot reconstruct missing operational history. Restricted/history-incomplete state does not automatically resume autonomous spending.

Device-only keys and anchors do not migrate. The local writer lease excludes cooperative writers of one local store; it does not fence another device, copied seed or replacement lock inode. Autonomous same-seed migration is unsupported while another instance may sign. There is no automatic destructive cleanup, portable encrypted seed-export format or complete-device rollback detector.

Native custody, installed availability and distribution are not qualified. A package build, synthetic fixture or unavailable-entrypoint check is not proof of signed peer isolation, Keychain durability, locked-screen operation, installation, update or removal. The service is unavailable for funding or production autonomy.
