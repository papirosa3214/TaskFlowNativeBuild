# Secure input
Bottom composer button opens a native sheet for pending owner-only requests. Multiple SecureFields submit directly to secret-inputs; no chat send. Local values cleared after submit/error and disappearance. Metadata polling every five seconds; empty/error hides button. Broker multi-field and single Bitwarden field supported by server. No build, tests or device installation performed. End-to-end safety not verified: do not use real secrets before explicit verification.

Retry update: explicit permanent-save consent, clearing on failure, status-only checks for unknown outcomes, fresh envelope after known rejection/rollback. No builds/tests/install. Atomic broker and server updates must be deployed together before use.
