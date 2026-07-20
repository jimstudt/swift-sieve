# Repository directives

These rules capture design decisions that are not obvious from individual
source files. They apply throughout this repository.

## Architecture

- Keep the public product and module named `Sieve`. Clients compile through
  `Sieve.compile(_:)` and execute through `Sieve.Program.execute`.
- Keep `Program` opaque, immutable, and `Sendable`. Its storage remains typed
  internal enums, arrays, numbers, and strings; do not expose an AST or public
  initializer.
- Keep the production target dependency-free and Foundation-free so it builds
  on Linux and Apple platforms.
- Compilation remains a three-stage pipeline: borrow `String.utf8Span`, run a
  complete lexer pass producing byte-range lexemes, then consume those lexemes
  into the typed program. No `Span` or source slice may escape its borrow.
- Do not materialize token strings in the lexer. Decode strings only when they
  enter the program representation.
- The lexer must retain its `returnComments` mode. The compiler uses `false`;
  lexer tests exercise both modes.
- Evaluation builds an action plan without side effects. A thrown execution
  error returns no partial plan, and callers are responsible for RFC 5228's
  recovery keep.
- Treat `Program.dump()` as a deterministic diagnostic rendering, not a
  round-trip serialization format. Explain discarded source information in
  emitted comments rather than retaining the original script in `Program`.
- Make DocC-style comments on every public API element.

## RFC behavior and extensions

- Treat RFC 5228's grammar and normative requirements as the source of truth.
  Preserve strict CRLF, NUL, ASCII, case, comparison, implicit-keep, and
  capability behavior unless an intentional limitation is documented here
  and in the README.
- Keep CRLF-only parsing as the default. The opt-in `tolerateBareNewlines`
  mode additionally recognizes LF and U+2028 LINE SEPARATOR everywhere CRLF
  is legal, normalizes them to CRLF inside string values, and continues to
  reject bare CR and U+2029 PARAGRAPH SEPARATOR.
- The intentional text limitation is UTF-8-only source and IR strings. Reject
  an `encoded-character` result that is not valid UTF-8 rather than replacing
  or silently changing octets.
- `fileinto`, `envelope`, `encoded-character`, `environment`, `relational`,
  `spamtest`, `spamtestplus`, `subaddress`, `virustest`, `reject`, and `ereject`
  are optional capabilities and must be declared with case-sensitive `require`
  before use.
  `reject` and `ereject` are independent capabilities.
- Keep comparator support deliberately limited to `i;octet`,
  `i;ascii-casemap`, and `i;ascii-numeric`. The first two are mandatory base
  comparators and need no `require`; numeric use requires the case-sensitive
  `comparator-i;ascii-numeric` capability.
- Implement `i;ascii-numeric` with arbitrary-length decimal-prefix comparison,
  including RFC 4790's leading-zero, trailing-nondigit, and positive-infinity
  rules. Do not narrow it to a Swift fixed-width integer.
- Restrict relational `:count` to `i;ascii-numeric`. Count header instances,
  semantic mailbox addresses, and non-null envelope addresses across every
  named field or part; a null reverse-path contributes zero.
- Treat `spamtestplus` as the capability that enables `:percent` on the
  `spamtest` test, not as a separate test command. Either spam capability may
  enable a non-percentage `spamtest`; prefer only `spamtestplus` when dumping a
  program that uses both forms.
- Normalize RFC 5235 through `Message.spamScore` (0...10), `spamPercentage`
  (0...100), and `virusScore` (0...5), all defaulting to zero. Use the base
  spam score to distinguish tested-clear percentage zero from not tested.
  Invalid or inconsistent scores cause an atomic semantic execution error.
- Trust only semantic scores from the message adapter. Extracting scanner
  results from authenticated headers or invoking scanners is outside the core
  library and must not be inferred from ordinary message content.
- Represent RFC 5233 decomposition as an optional semantic `Subaddress` on
  `Address`; never guess a separator from the local part. An absent value makes
  `:user` fall back to the complete local part and makes `:detail` unavailable,
  while an explicitly empty detail remains a matchable empty string.
- Supply RFC 5183 context through the optional `Sieve.Environment` argument to
  execution, never through `Sieve.Message`. Keep `phase` and `location`
  strongly typed in Swift and lower their enum raw values to script strings.
- Preserve the difference between an unavailable environment item (`nil`) and
  a present empty item (`""`). A missing item always makes the environment test
  false, including `:count`; an empty item has count zero.
- Resolve all eight RFC 5183 initial standard items explicitly. Route only
  names beginning with `vnd.` to `Environment.vendorExtension(_:)`; accept
  unknown future standard names at compile time and make them unavailable at
  execution until implemented.
- Treat remote environment information, especially `remoteHost`, as
  unauthenticated context unless the adapter establishes stronger guarantees.
- Default `Sieve.Message.supportsProtocolLevelRejection` to `false`. Executing
  `ereject` without that environment support is an atomic execution error;
  never silently upgrade `reject` to `ereject`.
- Permit rejection and delivery actions to coexist in a plan so the consumer
  can implement an archival site policy, while documenting that RFC 5429 does
  not recommend the combination. Prohibit more than one executed rejection.
- When adding an extension, update its capability recognition, command/test
  lowering, IR, evaluation, action interaction, message data, README support
  table, and RFC-linked tests together.
- Add new `Sieve.Message` requirements with a default unavailable
  implementation whenever possible, preserving existing conformers.
- This library plans actions only. Message delivery, mailbox existence,
  redirect submission, loop detection, SMTP/LMTP refusal, DSN/MDN generation,
  enhanced status codes, and response-encoding fallback belong to the plan
  consumer.

## Testing

- Use Swift Testing. Every conformance test or table row must carry an
  `RFCReference` with RFC number, section, source URL, and the exact sentence
  being tested. Mark engineering-only tests as implementation-level instead.
- Organize conformance tests by RFC section as the suite grows. Update the RFC
  coverage catalog with `tested`, `deferred`, or `notApplicable` status rather
  than silently skipping statements.
- Test messages should use the test-only JSON schema: octet size; case-folded
  header records with value arrays and optional semantic addresses; and tagged
  envelope values distinguishing an address from the null reverse-path.
- Every bug fix needs a focused regression test and an RFC reference when the
  behavior is normative.
- Run `swift test` and `swift build` before handing off changes. Preserve both
  macOS 26 and Linux compatibility.
