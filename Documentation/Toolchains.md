# Toolchain selection and updates

The supported contract is the Xcode 27 family, Swift tools 6.4, Swift 6 language mode and a minimum deployment target of macOS 27.3. Keep those requirements separate from the exact compiler and SDK used by a particular build. A Swift 6.4.2 compiler can build a tools-6.4 package; selecting a later SDK does not raise the package's macOS 27.3 deployment minimum. The package manifest remains the source of its language and minimum-platform requirements.

## Capture the build inputs

Before validation, record the default developer directory, any `DEVELOPER_DIR` or `TOOLCHAINS` override, the effective compiler path, Xcode version/build and the selected SDK version/path. These inspection commands do not change the selected tools:

```sh
xcode-select -p
xcodebuild -version
xcrun --find swift
xcrun swift --version
xcrun --sdk macosx --show-sdk-version
xcrun --sdk macosx --show-sdk-path
```

`DEVELOPER_DIR` can override the default reported by `xcode-select`; retain both observations when it is set. Record each additional platform SDK actually used by a consumer build. Do not treat the Swift language mode, package tools version, compiler version, SDK version and deployment target as interchangeable values.

The OpalCrypto build plugin also needs the Metal Toolchain component. Record its compiler version and both `metal` and `metallib` paths separately from Xcode and SDK observations. Verify availability through the selected developer tools; the compiler and library tool must form a usable pair. Finding the component does not prove a shader compiled or a runtime accelerator was qualified.

## Start a fresh validation lane

1. When the developer directory, IDE build, compiler, selected SDK or Metal component changes, allocate a new external scratch/output directory. Use fresh derived data for Xcode consumer builds as well. Keep old build directories and receipts bound to their original inputs; never relabel them with the new toolchain.
2. Preserve the reviewed source revision and dependency lock. Resolve and build against those locked revisions in the new lane; stop on a lock mismatch rather than silently updating dependencies. Keep normal compiler/plugin sandboxing, signing, entitlements and storage boundaries. An IDE update is not a reason to relax them.
3. Run the root [build and test workflow](../README.md#build-and-test), including the complete serial suite and the required Debug and named Release products. Record commands, toolchain observations, source/lock bindings and actual results. A successful build does not imply a test or installed-runtime pass.
4. Rebuild the Debug `AgentServiceFixture` used by the root process tests. Default discovery selects the executable beside the test bundle; any optional explicit `OPAL_AGENT_SERVICE_FIXTURE_EXECUTABLE` binding also requires the matching `OPAL_AGENT_SERVICE_FIXTURE_SHA256` for those exact new bytes. Keep Apple system-experience qualification bound to its actual source, tools and host; root tests alone cannot supply that proof.
5. Repeat affected artifact staging/static checks and consumer validation when those outputs form part of the claimed result. Retain the distinction between unavailable-entrypoint, synthetic native-service, signed native/custody, installed-system and distribution evidence. Toolchain validation supplies no new live-wallet or funding qualification.

Keep exact compiler, SDK and component versions with the build results they produced. Supported requirements remain the manifest and build contract; an SDK selection or successful build does not change them.
