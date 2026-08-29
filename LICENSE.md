# License

## Our artifacts

All work authored for this portfolio — audit reports, proof-of-concept tests, vulnerability
analyses, `audit_notes`, `audit_retro`, methodology, and this documentation — is licensed under
the **Creative Commons Attribution 4.0 International (CC BY 4.0)**.

You are free to share and adapt the material for any purpose, provided you give appropriate
credit and indicate if changes were made. Full terms:
https://creativecommons.org/licenses/by/4.0/legalcode

## Vendored and audited third-party code

This repository contains copies of third-party code that is **not** covered by the license above:

- Audited contest sources (Snowman, MyCut, Thunder Loan protocol code) — provided for
  reproducible evidence, retain their original licenses and copyrights.
- Vendored dependency trees under each `audits/*/evidence/lib/` (e.g. OpenZeppelin Contracts,
  forge-std) — retain their original licenses:
  - OpenZeppelin Contracts: MIT
  - forge-std: MIT / Apache-2.0
- The Snowman contest shipped its sources under its own repository license; see
  `audits/snowman/evidence/LICENSE`.

Nothing in this repository should be treated as production-audited or as a guarantee of any
specific outcome; audits are professional opinions, not warranties.