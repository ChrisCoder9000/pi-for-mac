# R06 and S32 offline checks

Run `bash Tests/PiAcceptance/pi9-privacy/run.sh` from the repository root on macOS with the same Swift toolchain used by the store tests. The command creates a disposable home and local folders. It never launches a browser. All URLs, credentials, site names, profile names, logs and crash reports in the test are fixtures.

## What the tests exercise

- The provider UI uses an in-memory credential store. Tests check opt-in for each provider, service and account separation, device-only attributes, replacement, independent revocation, review cancellation and a simulated entitlement error. They also reject malformed keys before storage or review, verify that a failed save preserves the prior valid credential and check that a failed reload clears any previous key from the window. A memory transport inspects one approved request. Changed, cancelled, disabled and replayed drafts must fail. Any unplanned transport or browser credential access aborts the test.
- The same process exports a full copy, a paired-folder bundle and a selected copy with all categories enabled while two fake credentials remain in memory. Positive controls ensure the bundles contain actual data. The scanner checks files in the disposable home, redirected output and uncompressed ZIP members for key, question, excerpt, instruction and answer markers. The scan covers UTF-8, both UTF-16 byte orders and a base64 prefix. It cannot rule out every encoding or transformation.
- Forced check-in, stats and crash-report calls must leave the disabled reporting stub unused. The diagnostics writer runs once after a simulated cancel and twice with local destinations. Each archive must contain 10 expected files, including current and previous logs and two recent crash reports. Old and unrelated reports must be absent. The checks cover ordinary and JSON-escaped addresses, query strings, labeled profile and query fields, site hiding, credentials, the home path, SSO, settings and retained safe options.
- The source checks inspect routing for Copy App Info, Task Manager, Arc sidebar restoration, performance reports and the warning in the export panel. They do not operate the clipboard, inspect a real Task Manager window or launch a trace.

## Boundaries

The test compiles the production store, sync writers and AI UI with temporary substitutes at the Keychain and HTTP boundaries. It checks the resulting executable for unexpected Security item and URLSession imports. The diagnostics fixture extracts the production writer, settings summary and site list. It substitutes synthetic pages, performance samples, GPU state and extensions, omits display and proxy enumeration, redirects ZIP staging and uses a cancelled panel. The reporting fixture instruments the disabled post method and omits the display UI. The test makes no live provider call, Apple account request or Keychain operation.

Normal page loads and site resources are separate from Pi reporting. Optional services include paired cloud sync and explicitly approved AI requests. Browser-managed background activity, extensions, search suggestions and other integrations need a separate first-launch traffic review. This offline test cannot certify their network behavior. Live helper output and arbitrary unlabeled text also remain outside the coverage.

Before sharing any diagnostics archive, inspect the extracted files for private information even when Hide site names is enabled.
