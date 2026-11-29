# Dependency advisory register

Last reviewed: 2026-11-29

This register records active advisories still present in the committed lockfiles. CI fails on every active high or critical npm advisory across the complete dependency graph and on actionable RustSec findings for the Android target. The two unmaintained Rust build-tool advisories below are explicitly ignored; they are not security fixes.

| Advisory | Locked dependency / path | Exposure in Miora | Current treatment |
|---|---|---|---|
| [RUSTSEC-2026-0543](https://rustsec.org/advisories/RUSTSEC-2026-0543.html) | `chrono` 0.4.45 via `serde_with` 3.24.0 → `tauri-utils` 2.10.3 in `web/src-tauri/Cargo.lock` | Transitive Tauri build/runtime utility dependency; Miora's own date and cycle domain uses `jiff` | All `chrono` versions are affected and RustSec lists no patched version. Keep tracking the upstream Tauri dependency graph; do not replace the crate by a fake compatibility patch. |
| [RUSTSEC-2024-0429](https://rustsec.org/advisories/RUSTSEC-2024-0429.html) | `glib` 0.18.5 in `web/src-tauri/Cargo.lock` | GTK3 Linux host backend; not used by the Android target | Patched upstream in `glib >=0.20.0`, while the current GTK3 host dependency chain remains on 0.18.5. Reassess when Tauri/Wry changes its Linux GTK dependency chain. |
| RUSTSEC-2026-0374 | `basic-toml` 0.1.10 | Transitive configuration/build tooling dependency | Unmaintained advisory only; narrowly ignored in the Android-target `cargo audit` command until its upstream consumer removes it. |
| RUSTSEC-2024-0370 | `proc-macro-error` 1.0.4 | Transitive procedural-macro tooling dependency | Unmaintained advisory only; narrowly ignored in the Android-target `cargo audit` command until its upstream consumer removes it. |

GitHub advisory GHSA-fc5q-39xc-vjpf for `picomatch` was withdrawn on 2026-11-18 and is no longer an active finding. It is not allowlisted by `.github/scripts/audit-npm.py`; that script checks every active high or critical npm finding and has no package-specific exception.

The `url` 2.5.8 dependency affected by RUSTSEC-2026-0592 was upgraded to 2.5.9 in `web/src-tauri/Cargo.lock`; the advisory's fixed version begins at 2.5.9. Re-check with `cargo audit` whenever Tauri's dependency graph or either Rust lockfile changes. The Rust lockfiles were also checked against ZIP advisories RUSTSEC-2026-0546 and RUSTSEC-2026-0548 and the `libz-sys` advisory RUSTSEC-2026-0544: neither `zip` nor `libz-sys` is present in either `Cargo.lock` or `web/src-tauri/Cargo.lock` at the review date.

A clean audit result means there are no unapproved findings in the scoped dependency set. It does not mean the upstream advisories in this register have disappeared. Remove entries only after the lockfile no longer contains the affected dependency or a patched release is verified.

## Resolved during the 2026-11-29 review

| Finding | Evidence | Resolution |
|---|---|---|
| [RUSTSEC-2026-0594](https://rustsec.org/advisories/RUSTSEC-2026-0594.html) | `cookie` 0.18.2 in `web/src-tauri/Cargo.lock`; patched release is 0.18.3 or later | Updated the committed lockfile to `cookie` 0.18.3 in commit `e041d58`. The Rust dependency audit passed on that commit. |
| GitGuardian keystore-password alert | The historical value was used only to password-protect a temporary CI smoke-test keystore generated under the GitHub runner's temporary directory. The keystore itself was not committed or uploaded as a workflow artifact. | The CI workflow now generates a fresh random 256-bit password for each run (commit `1155ca3`). The old literal remains in an earlier Git commit, so history-aware scanners may continue to identify that historical occurrence. The connected GitHub API does not expose repository Actions secret values, so production signing-secret reuse cannot be verified from this review. |

The current source scan found no committed keystore, private-key block, GitHub personal-access-token pattern, AWS access-key pattern, or hard-coded production signing password. The production release workflow requires `ANDROID_KEY_BASE64`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` from repository Actions secrets; those values are never read or printed by the release workflow.

