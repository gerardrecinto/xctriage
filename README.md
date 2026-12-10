# xctriage

**Live site:** [https://gerardrecinto.github.io/xctriage/](https://gerardrecinto.github.io/xctriage/)

![CI](https://github.com/gerardrecinto/xctriage/actions/workflows/ci.yml/badge.svg)

New here? When an Xcode build fails, this tool reads the long log for you and says what went wrong.

xctriage reads a failed Xcode or XCTest build log and tells you the likely cause and a suggested fix. It is for people who maintain Apple-platform CI and are tired of scrolling through thousands of log lines.

![demo](docs/assets/demo.gif)

## Try it on a sample log

You need macOS 14 or later with Swift 6 (comes with a current Xcode).

```bash
git clone https://github.com/gerardrecinto/xctriage.git
cd xctriage
swift build -c release
.build/release/xctriage analyze \
  Tests/XCTriageKitTests/Fixtures/xcodebuild_compile_failure.log --source xcodebuild
```

The first build downloads dependencies; its duration depends on your machine and network. The last command analyzes a sample log that ships in the repo. To analyze your own log, replace the path.

To skip the build, download the arm64 macOS binary from [Releases](https://github.com/gerardrecinto/xctriage/releases) instead.

## Example output

```
  COMPILATION ERROR
  CONFIDENCE  92%

  ROOT CAUSE
  Swift/ObjC unresolved symbol or type error

  SUGGESTED FIX
  Check import statements and module visibility. Run `xcodebuild -showBuildSettings`
  to verify framework search paths.

  FAILURE SITES
  MediaDecoder.swift:142:17
    use of unresolved identifier 'AVAssetTrackSegment'
  MediaDecoder.swift:156:9
    cannot convert value of type 'CMTime' to specified type 'Double'
  AudioBufferProcessor.swift:89:22
    value of type 'AVAudioFormat' has no member 'channelCapacity'

  (analysis: rule-based)
```

This is trimmed from a real run of the command above. The tool also prints the source, line count and run time.

## What it does and does not do

It does:
- Read `xcodebuild` console output, GitHub Actions logs, and `.xcresult` bundles (the last needs macOS with Xcode).
- Bound captured child output to 1 MiB per stream for remediation commands and 16 MiB for `xcresulttool` JSON. Oversized result output fails with a size-limit error.
- Match the log against 26 weighted regex rules and pick the highest weight. There are 8 failure categories, such as compilation error, test failure and runtime crash.
- Optionally ask Claude when no rule is confident. Use `--llm` and your own `XCTRIAGE_ANTHROPIC_API_KEY`. Without `--llm`, nothing is sent to Claude. With `--llm`, the log is redacted first by default; see [Privacy](#privacy-what-leaves-your-machine-with---llm). Slack output explicitly sends a report to your configured webhook.
- Keep a local SQLite record of failures over 90 days. Scores show failure occurrences per recorded failing build, not a measured failure rate across passing and failing runs.
- Print to the terminal, or output JSON, SARIF, GitHub annotations or a Slack message.

It does not:
- Fix your code on its own. The `remediate` command only proposes a patch, checks it in a throwaway worktree, and can open a draft pull request. It never merges.
- Give a calibrated probability. Confidence is the weight of the winning rule.
- Understand every log. If no rule matches, the result is `unknown` with 0% confidence.
- Run fully on Linux. A Dockerfile builds a subset that leaves out `.xcresult` parsing.

## More

- Try the rules in your browser: https://gerardrecinto.github.io/xctriage/
- [Changelog](CHANGELOG.md), [architecture decisions](docs/adr/), [runbooks](docs/runbooks/)

<details>
<summary>All commands and flags</summary>

```bash
# Analyze xcodebuild log
xctriage analyze xcbuild.log --source xcodebuild

# Analyze xcresult bundle
xctriage analyze build.xcresult

# Read from stdin (pipe from xcodebuild)
xcodebuild test -scheme MyApp 2>&1 | tee build.log | xctriage analyze - --source xcodebuild

# Claude fallback when confidence < 0.60 (the log is redacted before it is sent)
export XCTRIAGE_ANTHROPIC_API_KEY=sk-ant-...
xctriage analyze xcbuild.log --source xcodebuild --llm --redact

# Always use Claude
xctriage analyze xcbuild.log --source xcodebuild --llm-always --redact

# JSON output (pipe to jq, Jira, etc.)
xctriage analyze xcbuild.log --source xcodebuild --output json | jq .classification

# Post to Slack
xctriage analyze xcbuild.log --source xcodebuild \
  --output slack --slack-webhook https://hooks.slack.com/...

# SARIF 2.1.0 (upload to GitHub code scanning, or any other SARIF consumer)
xctriage analyze xcbuild.log --source xcodebuild --output sarif > results.sarif

# GitHub Actions annotations (::error/::warning workflow commands, no network/LLM needed)
xctriage analyze xcbuild.log --source xcodebuild --output github

# Show top flaky tests
xctriage flaky --n 20

# Exit with code 1 on failure: use in CI pipelines to gate merges
xctriage analyze xcbuild.log --source xcodebuild --exit-code

# Redaction is the default with --llm; this also prints what was stripped
xctriage analyze xcbuild.log --source xcodebuild --llm --redact --redaction-report

# See exactly what would be sent to Claude, without calling the API
xctriage analyze xcbuild.log --source xcodebuild --llm --redact --dry-run-prompt

# Send the raw, unredacted log (not recommended)
xctriage analyze xcbuild.log --source xcodebuild --llm --no-redact

# Standalone redaction, independent of --llm - pipe any file/log through it
xctriage redact xcbuild.log --report
```

### Privacy: what leaves your machine with `--llm`

Without `--llm` or `--llm-always`, nothing is sent anywhere. The rule classifier and flaky tracker run locally. Terminal, JSON, SARIF, GitHub, and Slack analysis reports are redacted before output.

With `--llm` (or `--llm-always`) and `XCTRIAGE_ANTHROPIC_API_KEY` set, and only when the Claude call is actually made (`--llm` makes it only when rule confidence is below the threshold), one HTTPS request goes to `https://api.anthropic.com/v1/messages`. It contains:

- Your API key, as the auth header.
- A fixed system prompt.
- The failure-context lines of the log, cut to 4,000 characters (the first 2,000 and the last 2,000 when longer). The rest of the log is not sent.

Nothing else is sent: not the whole log, not your source files, not the flaky database. The Slack, JSON and other outputs are separate and only go where you point them.

Redaction is on by default whenever the log goes to Claude and before an `analyze` report is written. `--redact` is accepted for clarity, and `--no-redact` sends raw text to Claude but does not disable report redaction. The scrubber (`Redactor`, deterministic regexes, no LLM) removes GitHub/Slack/Anthropic/OpenAI tokens, AWS access keys, private key blocks, JWTs, bearer tokens, credentials embedded in URLs, `KEY=value`-style secrets from CI environment dumps, `/Users/<name>` home paths, and email addresses. It is pattern based, so a secret in an unusual format can get through. `--redaction-report` shows what was stripped from the Claude request (category and count) without printing the secret. `--dry-run-prompt` prints the exact text that would be sent and exits before any network call, so check it before you wire `--llm` into CI. (`xctriage redact --keep-emails` is the standalone command's option and does not change `analyze`.)

`xctriage remediate` is different. It sends real file contents to Claude to generate a patch, and that path is not redacted, because a patch has to apply to the exact source or sandbox validation rejects it. Only run it on code you are willing to send to the API.

### CI gate mode with `--exit-code`

`--exit-code` returns 1 for a known failure category, a failure site, or a recognized error line. A file and line are not required.

Exit 0 means no failure was detected. It does not prove the build succeeded. Use this flag to gate on detected failures:

```bash
# In a Jenkinsfile post-build step
xctriage analyze build.log --source xcodebuild --exit-code

# In a GitHub Actions step
- run: xctriage analyze build.log --source xcodebuild --exit-code
```

### Check the rules against your own logs with `batch`

Before you rely on the rules, see how many of your past failures they recognize. Put failed-build logs (`.log` or `.txt`) in a folder and run:

```bash
xctriage batch ./failed-logs            # add --json for scripts, --threshold 0.8 to be stricter
```

It prints how many logs the rules classified at the confidence threshold, a count per category, and the logs no rule matched. It never calls Claude, never writes the flaky database and never changes your files. A passing build lands in the not-classified list by design; a real failure there means a rule is missing, so open it and add one. It reads one folder, not subfolders. On six logs (four from a deliberately broken Swift package and the two bundled samples) it classified 4: two compile errors and two test failures. It left a passing build, which is correct, and a SwiftPM `error: use of 'add' refers to instance method...` compile error, which is a real gap in the rules. The percentage measures rule coverage on your logs, not whether the suggested fix is right.

</details>

<details>
<summary>Install options</summary>

### Download binary (macOS)

Download the latest release zip from [Releases](https://github.com/gerardrecinto/xctriage/releases):

```bash
curl -L https://github.com/gerardrecinto/xctriage/releases/latest/download/xctriage-macos.zip -o xctriage-macos.zip
unzip xctriage-macos.zip
chmod +x xctriage
mv xctriage /usr/local/bin/xctriage
```

### Build from source

```bash
git clone https://github.com/gerardrecinto/xctriage.git
cd xctriage
swift build -c release
cp .build/release/xctriage /usr/local/bin/
```

</details>

<details>
<summary>Failure categories and CI sources</summary>

Each category is a kind of failure, and each rule is a pattern that recognizes one.

| Source | Flag | What it parses |
|---|---|---|
| xcodebuild | `--source xcodebuild` | `.swift`/`.m` file:line:col errors, XCTest case failures, linker errors, `** BUILD FAILED **` |
| xcresult bundle | `build.xcresult` (positional) | `xcrun xcresulttool --legacy` JSON: build errors, test failures |
| GitHub Actions | `--source github` | `##[error]` annotations, `::error file=` |
| Generic | `--source generic` | Rule-based fallback |

---

## Failure Categories

| Category | Patterns (26 total) | Apple CI example |
|---|---|---|
| `compilation_error` | unresolved identifier, type mismatch, linker, code sign | `use of unresolved identifier 'AVAssetTrackSegment'` |
| `test_failure` | XCTest case failed, XCTAssert failure, `** TEST FAILED **` | `Test Case '-[MediaTests testBitIdentical]' failed (2.3s)` |
| `flaky_test` | intermittent, async timeout, connection-in-test | `async operation did not complete within 2 seconds` |
| `resource_exhaustion` | OOM, Killed:9, disk full, DerivedData | `No space left on device`, memory pressure |
| `infra_failure` | xcode-select error, simctl boot timeout, git LFS | `simctl boot failed: timeout` |
| `dependency_failure` | SPM resolve failed, CocoaPods error | `swift package resolve failed: package not found` |
| `timeout` | build timeout, signal KILL | `Build timed out after 3600 seconds` |
| `runtime_crash` | Swift trap (fatalError/precondition/assertion), fatal signal, sanitizer report | `Fatal error: Unexpectedly found nil while unwrapping an Optional value` |

</details>

<details>
<summary>Architecture diagram</summary>

```
xcodebuild / xcresult bundle / CI log
            │
            ▼
┌─────────────────────────────────────────────────────────┐
│                        xctriage                         │
│                                                         │
│  ┌────────────────┐   ┌────────────────────────────┐    │
│  │  BuildLogParser│   │   XCResultParser (actor)   │    │
│  │  NSRegex rules │   │   xcrun xcresulttool wrap  │    │
│  │  Level detect  │   │   Codable JSON decode      │    │
│  └───────┬────────┘   └───────────┬────────────────┘    │
│          └──────────┬─────────────┘                     │
│                     ▼                                   │
│  ┌──────────────────────────────────────────────┐       │
│  │            RuleClassifier (struct)            │       │
│  │  26 NSRegularExpression rules                 │       │
│  │  8 categories + unknown · no network   │       │
│  └───────────────────┬──────────────────────────┘       │
│                      │ confidence < 0.60 AND --llm       │
│                      ▼                                   │
│  ┌──────────────────────────────────────────────┐       │
│  │          ClaudeClassifier (actor)             │       │
│  │  URLSession POST to Claude API               │       │
│  │  Ephemeral prompt cache · Codable response   │       │
│  └───────────────────┬──────────────────────────┘       │
│                      │                                   │
│                      ▼                                   │
│  ┌──────────────────────────────────────────────┐       │
│  │         FlakyTestTracker (actor)              │       │
│  │  SQLite WAL · 90-day window                  │       │
│  │  score > 0.70 → quarantine candidate         │       │
│  └───────────────────┬──────────────────────────┘       │
│                      │                                   │
│          ┌───────────┴──────────────┐                   │
│          ▼           ▼              ▼                    │
│     Terminal        JSON           Slack                 │
│     (ANSI)       (Codable)      (URLSession)             │
└─────────────────────────────────────────────────────────┘
```

</details>

<details>
<summary>A longer output example</summary>

```
$ xctriage analyze xcbuild.log --source xcodebuild --build-id ios27-5512

────────────────────────────────────────────────────────────
  xctriage
────────────────────────────────────────────────────────────
  ✗  COMPILATION ERROR
  build:  ios27-5512
  source: xcodebuild
  lines:  18
  time:   0ms

  CONFIDENCE
  ██████████████████░░ 92%

  ROOT CAUSE
  Swift/ObjC unresolved symbol or type error

  SUGGESTED FIX
  Check import statements and module visibility. Run
  `xcodebuild -showBuildSettings` to verify framework search paths.

  FAILURE SITES
  MediaDecoder.swift:142:17
    use of unresolved identifier 'AVAssetTrackSegment'
  MediaDecoder.swift:156:9
    cannot convert value of type 'CMTime' to specified type 'Double'
  AudioBufferProcessor.swift:89:22
    value of type 'AVAudioFormat' has no member 'channelCapacity'

  (analysis: rule-based)
────────────────────────────────────────────────────────────
```

Add `--llm` to fall back to Claude when rule confidence drops below 0.60:

```
$ export XCTRIAGE_ANTHROPIC_API_KEY=sk-ant-...
$ xctriage analyze xcbuild.log --source xcodebuild --llm --redact
```

</details>

<details>
<summary>Auto-remediation and CI pipelines</summary>

The included `Jenkinsfile` and `.github/workflows/ci.yml` both run xctriage on their own build output: a self-triaging pipeline that classifies its own failures instead of leaving that to whoever's on call.

The Jenkins pipeline runs resolve, SwiftLint, Semgrep, Trivy, build, test and remediation stages. GitHub Actions runs build/test/remediation in one job, Trivy in another, and CodeQL in its own workflow. A separate tag-triggered release workflow builds and archives the macOS binary.

A third workflow, `.github/workflows/claude-pr-review.yml`, is separate from both: it scores the PR diff itself (complexity, Swift 6 concurrency-safety, test coverage) on every pull request regardless of pass/fail, instead of reacting to a build/test failure. See `.github/scripts/pr_reviewer.py`.

`Dockerfile` builds the Linux-portable subset of xctriage (everything except `.xcresult` parsing, which needs a real Xcode install) - verified against `swift:6.0-noble`, including the three Linux-only portability fixes that took (CryptoKit, the implicit Darwin `SQLite3` module, `FoundationNetworking`) in this changelog's Unreleased section.

### Auto-Remediation

Both pipelines classify test failures with Claude before deciding what to do about them, and both apply the same rule: **the LLM only picks the failure category, it never picks the action.**

- A `flaky_test` verdict at 0.75+ confidence gets one automatic retry. If the retry passes, the build goes green and nobody gets paged for a flake.
- A `compilation_error` verdict gets a policy-gated remediation attempt instead: `xctriage remediate` fingerprints the failure, re-checks it against `RemediationPolicy` (category allowlist, confidence floor, forbidden paths), asks Claude for exactly one single-file unified diff, and proves that diff by applying it inside an isolated `git worktree` and actually running `swift build` + `swift test` there. If policy or the sandbox rejects it - wrong shape, too many files, still doesn't build, still doesn't pass - the command exits non-zero and the pipeline falls through to the same Slack notification as any other unhandled category. In these two pipelines nothing is applied to the working tree or opened as a PR: the CI jobs have a read-only token, and a passing proposal is archived as a build artifact for a human to read and apply by hand. Run by hand, `xctriage remediate --create-pr` can open a draft PR; it never merges.
- Every other category (dependency failure, OOM, timeout, infra failure) has no safe auto-fix, so the pipeline posts the LLM's suggested fix to Slack and leaves the build failed for a human.
- The flaky retry only ever happens once, and the remediation attempt only ever proposes, never applies. There's no loop, no escalating retry count, and category eligibility is enforced by `RemediationPolicy` in code, not by pipeline logic trusting the model's word for it.

**Jenkinsfile** (`stage('Auto-Remediate (LLM)')`):

```groovy
if (category == 'flaky_test' && confidence >= threshold) {
    sh 'swift test --enable-code-coverage 2>&1 | tee "${TEST_LOG}"'
    currentBuild.result = 'SUCCESS'
} else if (category == 'compilation_error') {
    def status = sh(script: '"${XCTRIAGE_BIN}" remediate "${TEST_LOG}" --source "${CI_SOURCE}" --repo-root "${WORKSPACE}" --out "${REMEDIATION_DIFF}"', returnStatus: true)
    if (status == 0) {
        archiveArtifacts artifacts: "${REMEDIATION_DIFF}", allowEmptyArchive: true
    }
    sh '"${XCTRIAGE_BIN}" analyze "${TEST_LOG}" --source "${CI_SOURCE}" --llm --output slack'
} else {
    sh '"${XCTRIAGE_BIN}" analyze "${TEST_LOG}" --source "${CI_SOURCE}" --llm --output slack'
}
```

**GitHub Actions** (`.github/workflows/ci.yml`):

```yaml
- name: "Auto-Remediate: retry flaky test"
  if: >
    steps.test.outcome == 'failure' &&
    steps.classify.outputs.category == 'flaky_test' &&
    fromJSON(steps.classify.outputs.confidence) >= fromJSON(env.FLAKY_CONFIDENCE_THRESHOLD)
  run: swift test 2>&1 | tee test.log

- name: "Auto-Remediate: propose sandboxed patch (compilation_error)"
  id: propose_patch
  if: >
    steps.test.outcome == 'failure' &&
    steps.retry.outcome != 'success' &&
    steps.classify.outputs.category == 'compilation_error'
  continue-on-error: true
  run: "$XCTRIAGE_BIN" remediate "$TEST_LOG" --source "$CI_SOURCE" --repo-root . --out "$REMEDIATION_DIFF"
```

Nothing above is an inline literal buried in a step: the confidence threshold, log paths, xctriage binary path, and Trivy severity are all named pipeline variables (Jenkins build parameters and `environment {}` entries; GitHub Actions job-level `env:`), and the agent label / credential IDs are controller-level overrides (`env.XCTRIAGE_AGENT_LABEL`, `env.XCTRIAGE_ANTHROPIC_CREDENTIAL_ID`, `env.XCTRIAGE_SLACK_CREDENTIAL_ID`) rather than build parameters, since those pick *where* and *as whom* the pipeline runs and shouldn't be settable by whoever triggers a build.

</details>

<details>
<summary>Design docs and what is not built</summary>

The commands above describe implemented behavior; external services and CI credentials need your own configuration. `docs/architecture/` has a four-part design review of what a larger version of this project could look like: an agentic remediation pipeline coordinating multiple specialized agents over an Agent-to-Agent (A2A) protocol, continuous deployment with GitOps and canary rollout, a formal privacy/security threat model, and platform-scale operations.

It's written as a proposal, not a changelog. Every claim in it is tagged `(MEASURED)` when it's true of the code in this repo today, or `(TARGET)` when it's a design goal with nothing built behind it yet. That distinction is the whole point of the document: it exists to be clear about the gap between what's shipped and what's proposed, not to blur it.

- [High-Level Architecture](docs/architecture/HIGH_LEVEL_ARCHITECTURE.md) - one diagram, shape legend and decision diamonds, the real CI flow and the target CD flow side by side
- [Part A - Agentic Architecture & Auto-Remediation](docs/architecture/PART_A_AGENTIC_ARCHITECTURE_SECTIONS_1-33.md)
- [Part B - Continuous Deployment & DevOps System Design](docs/architecture/PART_B_DEVOPS_SYSTEM_DESIGN_SECTIONS_34-114.md)
- [Part C - Privacy, Security & Reliability](docs/architecture/PART_C_PRIVACY_SECURITY_PHILOSOPHY_SECTIONS_115-210.md)
- [Part D - Product, Operations & Final Review](docs/architecture/PART_D_PRODUCT_OPERATIONS_SECTIONS_211-307.md)
- [Target: Actions Runner Controller + Argo CD](docs/architecture/TARGET_ARC_AND_ARGOCD_DESIGN.md) - the concrete shape of the GitOps piece above, including why ARC can't host the macOS build job at all
- [Architecture Decision Records](docs/adr/) - 8 ADRs on the parts that are real, each with alternatives and why they were rejected
- [Runbooks](docs/runbooks/) - 5 operational runbooks for real failure modes, including the one that found and fixed an actual bug in `SandboxValidator`

Three diagrams, drawn straight from the real code (not the target design):

<img src="docs/assets/remediation-state-machine.svg" alt="Remediation state machine: patchProposed to validating to sandboxPassed/sandboxFailed to prOpened/prFailed/policyRejected" width="49%"> <img src="docs/assets/security-boundaries.svg" alt="Trust boundaries: untrusted input, LLM proposal, deterministic policy gate, sandbox, draft PR, human approval" width="49%">

<img src="docs/assets/ci-pipeline.svg" alt="xctriage's own CI pipeline, read from .github/workflows/ci.yml" width="98%">

</details>

<details>
<summary>Swift 6 concepts used</summary>

Rather than a feature checklist, here is how each concept appears in the actual code:

**`actor` for concurrent state**
- `ClaudeClassifier`: actor protects concurrent URLSession calls; no data races possible on API key / model config
- `XCResultParser`: actor wraps `Process` subprocess execution; multiple callers can't interleave xcresulttool spawns
- `FlakyTestTracker`: actor serializes all SQLite reads/writes; replaces NSLock or DispatchQueue

**`async/await` with `withCheckedThrowingContinuation`**
- `XCResultParser.run()`: converts `Process.terminationHandler` callback to async; no nested completion handlers
- `ClaudeClassifier.post()`: `URLSession.data(for:)` is async; entire network path is await-able

**Custom `Error` enum**
- `TriageError: Error, Sendable`: all failure modes are named cases: `.xcresultToolFailed(Int32, String)`, `.claudeAPIError(Int, String)`, `.fileNotFound(String)`, `.parseError(String)`

**`Sendable` throughout**
- All model types are `Sendable` value types (`struct`, `enum`)
- `DBHandle: @unchecked Sendable`: wraps `OpaquePointer` so actor `deinit` can close SQLite without violation

**`Codable` for xcresult JSON**
- `XCResultSummary`, `XCResultAction`, `XCResultIssueSummary`, `XCResultTestFailureSummary`: plain structs decoded against xcresulttool `--legacy` output after `unwrapLegacyEnvelope` strips Apple's `{"_type", "_value"/"_values"}` wrapper recursively, once, up front - rather than a custom `CodingKeys`/nested-wrapper-type per field

**`NSRegularExpression` at module level**
- All 9 patterns compiled once in `BuildLogParser` static constants: avoids per-call recompilation across every build log line

**`CommandConfiguration` + `AsyncParsableCommand`**
- `swift-argument-parser` integration for `analyze`, `remediate`, and `flaky` subcommands with typed flags and options

</details>

<details>
<summary>Run the tests</summary>

```bash
swift test                          # 232 tests
swift test --enable-code-coverage   # with coverage
swift build -c release              # build binary
bash scripts/make_demo.sh           # run demo fixtures
```

The Pages demo has browser regression checks at mobile and desktop widths, including sample classification, accessibility, reduced motion, loading failures and JavaScript disabled:

```bash
npm ci --ignore-scripts
npx playwright install --with-deps chromium firefox webkit
python3 scripts/build_site.py
npm run test:site
```

</details>

Optional paid help: [scoped reviews and setup](SUPPORT.md).
