# GitHub workflow

Recommended repository: **private** `REA-Windows`.

- Never commit Windows ISO/WIM/ESD, drivers, installers, license keys, product keys, personal logs, or hardware identifiers beyond the generic reference profile.
- Commit scripts and configuration only.
- Use branches: `main` (known-good), `dev` (work), `feature/*` (isolated changes).
- Each optimization must have a before/after audit and a rollback path.
- Tag only tested images, e.g. `v0.1.0-preview`.
- Store ISO artifacts locally or in a private release/storage location after checking size and licensing; do not put Windows media into normal Git history.
