# ADR: Support One Major iOS Version Back

- Issue: N/A
- Status: **Accepted**

## Context

An update to [swift-nio-imap](https://github.com/apple/swift-nio-imap) requires iOS 26 as a minimum deployment target. We were targeting iOS 18 (two major versions back) for roughly 15% additional user coverage, which would mean pinning swift-nio-imap to 0.5.0. iOS 26 supports devices back to 2019, adoption will be high by the time the app is released, and we will have to move off iOS 18 at some point, ideally before release.

## Decision

We support one major iOS version back, which sets our minimum deployment target to iOS 26. This was agreed by the team, with sign-off from Alessandro ("yup yup").

## Outcomes

### Positive Outcomes

- No pinned dependencies; we can track the latest swift-nio-imap.
- Access to current iOS APIs and security fixes.

### Negative Outcomes

- Users on iOS 18 (roughly 15% coverage) and devices that cannot run iOS 26 are not supported.
