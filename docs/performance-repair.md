# 1.2.1 performance repair — not device acceptance

User feedback: 1.2.0 did not hide the target and both the module and APK lagged on their Android 17 / KernelSU / LSPosed device. This is a failed device result, not a successful release. The exact slow device stack and missed access route have not been captured, so the following are measured host hot-path fixes, not a confirmed diagnosis of that device.

## Changes
- Empty native rules return before path resolution. Java/native private-app and system paths no longer perform a filesystem canonicalization on every missed probe. Supported storage-root paths still resolve aliases; these can still cost more than private paths. Removed the duplicate BlockGuardOs hook layer while retaining Linux and public File/NIO coverage.
- Known Android FUSE storage aliases normalize to the configured user-storage path in Java and native policy. This is deterministic policy coverage, not proof of an Android 17 mount layout or injected hook.
- Native directory iteration caches a canonical directory base once per open, not readlink + realpath per ordinary entry. Symlink and unknown-type entries keep the full check; closedir clears cached entries. Raw syscalls and already-open descriptors remain outside the guarantee.
- KSU reads the namespace ID before status/comm, skips already-processed namespaces, uses shell read instead of cat/tr, and does no proc walk when no active rules, mounts or ownership records exist. A rejected daemon does not suppress an eligible app in the same namespace.
- KSU local reconciliation remains every five seconds; cross-namespace discovery is once per six local checks (~30 seconds plus work). Configuration actions scan immediately. New-app masking can wait until that scan. Expired temporary rules bypass discovery throttling on the next five-second local tick, retrying every tick if reconciliation fails. User disable/delete/safe-on operations still attempt cross-namespace restoration immediately under the action lock. The five seconds is the maximum scheduled sleep, not a hard wall-clock restoration guarantee: locks, scan cost, process churn or failed unmounts may delay completion and remain errors, never success. This reduces routine scan frequency, but is explicitly not a process-start security boundary.

## Reproduction
`bash tests/native_perf.sh` compiles with `-O2`, warms 1000 calls, then measures 7 batches of 5000 stat calls on `/proc/self/stat`. Its canonicalization counter is the regression assertion; wall time depends on the host.

On this Linux host, baseline `7a3ec20` with only the counter instrumented vs this patch with the identical probe:

| rules | base median us/call | patched median us/call | canonicalizations across 35000 probes |
|---|---:|---:|---|
| none | 2.979 | 0.702 | 35000 -> 0 |
| configured managed path | 2.877 | 1.267 | 35000 -> 0 |

These are roughly 76% / 56% lower host wrapper times for this one unrelated-path workload, not Android FPS, battery, UI latency or proof the phone no longer lags. Storage-tree access, JNI/Java hook overhead and actual namespace scan costs are not represented by this microbenchmark.

`tests/native_view.sh` exercises selected/control/restore, exact-file/dir boundaries, symlink alias access, relative openat, concurrent readers and configuration swaps on real Linux files. `tests/test_namespace_budget.py` exercises idle scan avoidance, eligible shared namespaces and service scan cadence without entering real namespaces. JVM tests cover policy aliases and boundaries.

## Still unverified
No actual LSPosed-injected selected/control/restore test, Android 17 acceptance, or real-phone lag benchmark has passed here. Build/lint/JVM, Linux wrappers and provider IPC are separate evidence. The user's original no-hiding outcome remains unresolved until a real injected access route is verified; do not describe this patch as a confirmed fix for their device.

## Failure-chain review (static, not device verification)
- `handleLoadPackage` skips the module itself and framework UID, then reads the UID/package-authenticated provider at `Application.attach`. It is a process-start snapshot; early access before attach, isolated processes, shared UIDs, and later config edits without a full process restart do not get this view.
- Saving grants configured target packages read-URI visibility; the provider checks package/UID and Android user before returning only that package's rules. IPC/build tests do not prove this call succeeds inside an LSPosed-injected Android 17 app.
- APK contains legacy Xposed Java/native entry assets and both arm64-v8a/x86_64 libraries. `native_init` installs resolved libc symbols; `configureNative` reports the successful count. Packaging/symbol presence does not prove runtime loading or that a missed access goes through those symbols.
- Added managed Android alias semantics can cover previously unmatched lexical aliases when canonicalization is unavailable. No trace from the failing phone proves which path it uses. Direct syscalls, MediaStore/another process, pre-opened descriptors and cached listings remain uncovered.
- No usable AVD or KVM device was available for this follow-up. Do not convert these static observations into a claim that original no-hiding or device lag is fixed.
