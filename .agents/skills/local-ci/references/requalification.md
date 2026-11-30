# Requalification

Follow `_protocol/delivery/REQUALIFICATION.md`.

Local-specific invariant: every command result is valid only for the exact Candidate SHA and profile fingerprint recorded with it. A new SHA or material profile change requires a complete new Local CI run. Base-only drift follows the profile's identity rule: re-resolve the current effective/synthetic candidate and continue when it is constructible. Return to Development only for an actual conflict, candidate-construction failure, or explicit repository synchronization rule.
