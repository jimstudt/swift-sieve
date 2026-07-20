# Sieve

> [!WARNING]
> **This is a lightly used, experimental implementation.** Do not expect
> support, API stability, timely fixes, or production-readiness guarantees.
> Independently review and test it before allowing it to control real mail.

`Sieve` is a dependency-free Swift implementation of the email filtering
language defined by [RFC 5228](https://www.rfc-editor.org/rfc/rfc5228.html).
It compiles a script once, then evaluates the opaque program against semantic
message data to produce an atomic action plan.

The current implementation supports:

| Standard | Capabilities |
| --- | --- |
| [RFC 5228](https://www.rfc-editor.org/rfc/rfc5228.html) | Core language, `fileinto`, `envelope`, and `encoded-character` |
| [RFC 5183](https://www.rfc-editor.org/rfc/rfc5183.html) | `environment` |
| [RFC 5231](https://www.rfc-editor.org/rfc/rfc5231.html) | `relational` with `:value` and `:count` |
| [RFC 5233](https://www.rfc-editor.org/rfc/rfc5233.html) | `subaddress` with `:user` and `:detail` |
| [RFC 5235](https://www.rfc-editor.org/rfc/rfc5235.html) | `spamtest`, `spamtestplus`, and `virustest` |
| [RFC 5429](https://www.rfc-editor.org/rfc/rfc5429.html) | `reject` and `ereject` |

## Requirements

- Swift 6.2 or later
- Linux, or the Apple 26-generation operating systems

The compiler reads `String.utf8Span` directly. `UTF8Span` requires the newer
Apple standard-library runtime and is not back-deployed by this package.

## Installation

Add this repository to a Swift package and depend on the `Sieve` product:

```swift
dependencies: [
    .package(url: "https://github.com/jimstudt/swift-sieve.git", from: "0.1.0"),
],
targets: [
    .target(name: "MailRules", dependencies: ["Sieve"]),
]
```

## Use

```swift
import Sieve

let source = #"if header :contains "Subject" "meeting" { keep; }"#
let program = try Sieve.compile(source)
let actions = try program.execute(message: message)
```

For diagnostics, an opaque program can be rendered as canonical source-like
text:

```swift
print(program.dump())
```

The dump is intended for inspection rather than recompilation. Its leading
comments describe source details discarded during compilation, including
comments, `require` declarations, original casing, numeric quantifiers, and
literal spelling. It also reports optional capabilities that can be inferred
from the lowered program.

Compilation is RFC-strict by default and accepts only CRLF line endings. To
read scripts rewritten by software that emits LF or U+2028 LINE SEPARATOR,
select the tolerant mode:

```swift
let program = try Sieve.compile(
    source,
    newlineMode: .tolerateBareNewlines
)
```

Tolerant line endings inside quoted and multiline strings are normalized to
CRLF in the compiled value. A bare CR and U+2029 PARAGRAPH SEPARATOR remain
invalid.

`Sieve.Program` is immutable and `Sendable`; its enum-and-array representation
is intentionally private. `execute` returns `[Sieve.Action]` in script order:

- `.keep`
- `.fileInto(mailbox:)`
- `.redirect(address:)`
- `.discard`
- `.reject(reason:)`
- `.ereject(reason:)`

Exact duplicate `keep` and `fileinto` deliveries are suppressed. If no action
cancels implicit keep, the returned plan contains `.keep`.

Execution defaults to 100 total actions and 10 redirects. Pass a custom
`Sieve.ExecutionLimits` to apply different site policy:

```swift
let actions = try program.execute(
    message: message,
    environment: environment,
    limits: .init(maximumActions: 25, maximumRedirects: 3)
)
```

Evaluation is atomic. If execution throws, no partial plan is returned; the
caller must perform the implicit keep required by RFC 5228 section 2.10.6.
Delivery, mailbox policy, redirect loop detection, SMTP/LMTP refusal, and
generation of rejection notifications remain responsibilities of the caller
that performs the plan.

## Message contract

Applications supply already-decoded, semantic message information:

```swift
struct Mail: Sieve.Message {
    var size: UInt64

    // RFC 5235 normalized results. All three default to zero.
    var spamScore: UInt8       // 0...10
    var spamPercentage: UInt8  // 0...100
    var virusScore: UInt8      // 0...5

    // Return true only when the current execution environment can reject the
    // message at the protocol level. The protocol's default is false.
    var supportsProtocolLevelRejection: Bool

    func headerValues(for name: String) -> [String] { /* ... */ }
    func addresses(inHeaderNamed name: String) -> [Sieve.Address]? { /* ... */ }
    func envelopeAddress(for part: String) -> Sieve.EnvelopeAddress? { /* ... */ }
}
```

Header lookup must be ASCII case-insensitive. Header strings must already be
unfolded and decoded into Unicode. Parsed addresses contain the addr-spec,
local part, and domain without phrases, comments, groups, or source routes.
When a detail is encoded, adapters can also supply semantic RFC 5233 parts:

```swift
let recipient = Sieve.Address(
    value: "ken+sieve@example.org",
    localPart: "ken+sieve",
    domain: "example.org",
    subaddress: .init(user: "ken", detail: "sieve")
)
```

Subaddress syntax is site-specific, so the library never guesses separators.
With no `subaddress`, `:user` compares the complete local part and `:detail`
has no candidate to match. An explicitly empty `detail` remains a present,
matchable empty string.
Returning `nil` from `addresses` means the field is not address-bearing;
returning `[]` means it is address-bearing but has no usable address.

Raw RFC 5322 and MIME parsing is deliberately outside this package. A separate
adapter package can provide that functionality later.

## Environment contract

RFC 5183 execution context is supplied separately from message data and is
optional:

```swift
struct Context: Sieve.Environment {
    var domain: String? = "example.com"
    var host: String? = "mx.example.com"
    var location: Sieve.EnvironmentLocation? = .mailDeliveryAgent
    var phase: Sieve.EnvironmentPhase? = .during

    func vendorExtension(_ name: String) -> String? {
        name == "vnd.example.queue" ? "priority" : nil
    }
}

let actions = try program.execute(message: message, environment: Context())
```

The remaining standard properties—`name`, `remoteHost`, `remoteIP`, and
`version`—also default to `nil`. A `nil` value means the item does not exist,
so its test fails even for `:count "eq" "0"`. An empty string means the item
exists but is empty and therefore has a count of zero. The vendor callback is
used only for names beginning with `vnd.`. Remote host names may come from
untrusted DNS data and must not be treated as authenticated identities.

## Standards notes

Sieve source is accepted as a Swift `String`, and every compiled literal must
remain valid UTF-8. RFC 5228 also permits arbitrary non-UTF-8 string octets;
this implementation intentionally rejects an `encoded-character` expansion
that would produce invalid UTF-8.

Outside strings and comments, the compiler enforces ASCII input and rejects
NUL. Strict mode accepts line endings only as CRLF; the opt-in tolerant mode
also accepts LF and U+2028 LINE SEPARATOR. Capability names remain
case-sensitive; language identifiers and tags are ASCII case-insensitive.

RFC 5231 relational matching supports `gt`, `ge`, `lt`, `le`, `eq`, and
`ne`. Comparator support is deliberately limited to `i;octet`,
`i;ascii-casemap`, and RFC 4790's `i;ascii-numeric`. The numeric comparator
requires the case-sensitive `comparator-i;ascii-numeric` capability and uses
arbitrary-length unsigned decimal prefixes. Values that do not begin with a
digit compare as positive infinity. `:count` is restricted to this numeric
comparator and aggregates header instances, semantic addresses, or envelope
addresses as RFC 5231 specifies.

RFC 5235 status tests consume normalized values supplied by `Sieve.Message`;
the library does not inspect headers or run spam or virus scanners.
`spamtestplus` is a capability upgrade rather than a separate test command:
scripts still use `spamtest`, with `spamtestplus` enabling `:percent`.
`spamScore == 0` and `virusScore == 0` mean not tested or unknown. A base spam
score greater than zero records that testing occurred, allowing
`spamPercentage == 0` to mean tested and clear. Values outside the documented
ranges cause an atomic execution error. Message adapters are responsible for
ensuring that scores come from trusted scanners rather than spoofable message
content.

`reject` and `ereject` are separately gated capabilities. Executing `ereject`
requires `Message.supportsProtocolLevelRejection` to be `true`; otherwise
execution throws atomically. A `reject` action is never silently upgraded to
`ereject`. The action-plan consumer is responsible for RFC 5429's transport,
DSN/MDN, enhanced-status-code, and UTF-8 response handling. This package allows
a rejection action and delivery action to coexist in a plan so a site can
apply an archival policy, although RFC 5429 does not recommend that combination.

## Not currently implemented

The following published extension RFCs represented in the
[IANA Sieve Extensions registry](https://www.iana.org/assignments/sieve-extensions/sieve-extensions.xhtml)
are not currently implemented:

| Standard | Extension capabilities or features |
| --- | --- |
| [RFC 3894](https://www.rfc-editor.org/rfc/rfc3894.html) | `copy` and `:copy` |
| [RFC 5173](https://www.rfc-editor.org/rfc/rfc5173.html) | `body` |
| [RFC 5229](https://www.rfc-editor.org/rfc/rfc5229.html) | `variables` |
| [RFC 5230](https://www.rfc-editor.org/rfc/rfc5230.html) | `vacation` |
| [RFC 5232](https://www.rfc-editor.org/rfc/rfc5232.html) | `imap4flags` and `:flags` |
| [RFC 5260](https://www.rfc-editor.org/rfc/rfc5260.html) | `date` and `index` |
| [RFC 5293](https://www.rfc-editor.org/rfc/rfc5293.html) | `editheader` |
| [RFC 5435](https://www.rfc-editor.org/rfc/rfc5435.html) | `enotify` |
| [RFC 5463](https://www.rfc-editor.org/rfc/rfc5463.html) | `ihave` and `error` |
| [RFC 5490](https://www.rfc-editor.org/rfc/rfc5490.html) | `mailbox`, `mboxmetadata`, `servermetadata`, and `:create` |
| [RFC 5703](https://www.rfc-editor.org/rfc/rfc5703.html) | MIME-part tests, iteration, extraction, enclosure, and replacement |
| [RFC 6009](https://www.rfc-editor.org/rfc/rfc6009.html) | DSN and Deliver-By envelope and redirect extensions |
| [RFC 6131](https://www.rfc-editor.org/rfc/rfc6131.html) | `vacation-seconds` |
| [RFC 6134](https://www.rfc-editor.org/rfc/rfc6134.html) | `extlists` |
| [RFC 6558](https://www.rfc-editor.org/rfc/rfc6558.html) | `convert` |
| [RFC 6609](https://www.rfc-editor.org/rfc/rfc6609.html) | `include` |
| [RFC 6785](https://www.rfc-editor.org/rfc/rfc6785.html) | `imapsieve` |
| [RFC 7352](https://www.rfc-editor.org/rfc/rfc7352.html) | `duplicate` |
| [RFC 8579](https://www.rfc-editor.org/rfc/rfc8579.html) | `special-use` |
| [RFC 8580](https://www.rfc-editor.org/rfc/rfc8580.html) | `fcc` |
| [RFC 9042](https://www.rfc-editor.org/rfc/rfc9042.html) | `mailboxid` |
| [RFC 9671](https://www.rfc-editor.org/rfc/rfc9671.html) | `processcalendar` |

This list covers published RFCs for IETF-controlled language extensions. It
does not include vendor namespaces, the draft `regex` registration,
notification transport methods, or the separate ManageSieve protocol.

## Development

```sh
swift build
swift test
```

Conformance tests carry structured references to the RFC number, section, and
exact sentence under test. See `AGENTS.md` for contribution rules.

## License

Sieve is available under the MIT License. See `LICENSE`.
