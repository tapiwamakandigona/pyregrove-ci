# Pyregrove public Android builder

This branch contains **build instructions, a public upload certificate and
encrypted build inputs only**. The game source, current handoff and Play listing
belong in the private `tapiwamakandigona/pyregrove` repository.

Pushes on `build/**` run **Private source - signed Android**.
The workflow restores the existing signing secrets, verifies the permanent
certificate, decrypts only temporary game inputs and runs:

1. Godot 4.8 import and Compatibility self-tests at two phone resolutions.
2. Four-ABI AAB export, final signing and package/version/16 KB checks.
3. Universal APK generation and an independent `apksigner` certificate check.

Successful runs publish **only** the signed APK/AAB, SHA-256 hashes and bounded
validation JSON. Source, store content, signing files and raw build/test logs
are never artifacts and never public log output, even when a build fails.

## Signing

Existing repository Actions secrets:
`UPLOAD_KEYSTORE_B64`, `KEY_PROPERTIES_B64`. No new token is required.
The permanent upload-certificate SHA-256 is:

`286c4760f1801269550fe40658e6255c96107713690d0e4353cbe76bccee8ffd`

Never regenerate the key to solve a build failure. Ask the owner to check the
existing repository secrets if the restore stage fails. A public failure reveals
only its stage; reproduce private source failures in the private checkout.

## Next build

Start in the **private repo's `HANDOFF.md`**, not here. Follow its
`docs/BUILD_WORKFLOW.md`: commit source/store/handoff privately, package tracked
game inputs to this builder checkout, review the public diff, push a new
`build/...` branch and record the green build link in the private handoff.
`build.json.source_commit` identifies the private snapshot; ciphertext is split
into sub-24 MiB parts for GitHub.

This independent build-only branch deliberately leaves public `main`, Pages and
older branches/history unchanged. Their older source is **not removed** by this
work. No Play upload, repository merge or promotion happens automatically.
An APK necessarily contains executable game code/assets; this is private source
transport, not a reverse-engineering guarantee.
