## 0.1.0

* Add provider-independent simulation and app input with validation and duplicate detection.
* Trace guard redirects, dispatch and observed destinations in a redacted timeline.
* Include Navigator and go_router adapters, a built-in Flutter Material panel and a sign-in demo.
* Return request handles from simulation and provider input. Require a request for destination assertions and use expectCurrentDestination for global checks.
* Preserve request context through asynchronous dispatch, explicit router metadata, resets and disposal.
* Add path masking, sanitized JSON export and debug-only request groups with filters, dispatch duration and destination comparisons.
* Test Flutter 3.35.0 and stable in CI.
