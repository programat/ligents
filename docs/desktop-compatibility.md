# Desktop compatibility

Ligents ships in monitoring mode. There are **no certified switching configurations**.
A monitored profile is not proof of the active Desktop account.

| Evidence | Check | Result and safe behavior |
| --- | --- | --- |
| macOS 26.3.1 arm64, Desktop 26.1215.40051 | Compare bundle version and runtime with the approved matrix | No approved tuple. Do not import or change credentials. |
| CLI 0.178.0 and bundled 0.179.0-alpha.5.1 | Compare generated app-server request and account types | Both expose account/read, login/start under account, and thread/loaded/list. No account/switch observed. A separate server reports its own session. Nullable email and workspace name cannot prove a stable user/workspace pair. Show a dash. |
| Storage | A regular 0600 file existed. No explicit top-level store override observed. | File presence alone cannot establish ownership or effective storage. Never change storage settings. |
| Busy state | A list of loaded threads is not a global busy signal | Missing authoritative idle proof blocks restart. |
| Other writers | An app lock cannot exclude CLI and IDE writers | Missing exclusive access blocks writes even with an idle app. |

## Acceptance still required

On a separately approved, isolated installation, record the versions, storage mode, identity and activity signals, and exclusive ownership evidence. Use two authorized accounts and synthetic data. Check Personal → TISIT → Personal, first with native sign-in, then with the candidate integration. Record pass/fail for the same thread ID, a random phrase unique to that thread, a fresh memory-only fact per direction, a local test skill and independent proof of the account serving the next request. Repeat after token rotation and reboot. Do not collect tokens, prompts or user identifiers in reports. A CLI resume or a file on disk does not pass this gate.

## Isolated validation

The Swift tests use an application-independent runtime storing only synthetic
markers in a fresh temporary directory. They never read external credentials.
The mock vault and the system Keychain adapter are separate. Keychain access
and the application lifecycle are unverified on a live installation.

| Input | Expected result |
| --- | --- |
| Valid fixture, original credential rotated during use | Both directions verified, the newer source marker survives |
| Unknown version, mode, owner mismatch, symlink, API key or malformed fixture | Reject without replacing the file |
| Busy, concurrent writer, timeout or missing vault entry | No commit |
| Verification failure while the transaction still owns the file | Restore the previous marker and verify it |
| External change or interrupted journal | Keep the external value and block retries pending manual review |

Saved credentials must be independent of monitoring sessions. Removing a
switching credential must leave the monitored profile and active Desktop
untouched. An unfinished journal is never permission to replay a write.
If interrupted, check the sign-in in Desktop, retain the current session
and keep switching disabled until the state can be reconciled. Never copy
credentials, chat contents or raw OAuth responses into a diagnostic report.
