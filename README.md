# Pyregrove public Android builder

This repository's current build tree contains **build instructions, a public
upload certificate and encrypted build inputs only**. Game source, the current
handoff and Play listing belong in private `tapiwamakandigona/pyregrove`.

Pushes to `main` and `build/**` run **Private source - signed Android**.
The workflow restores the existing signing secrets, checks the permanent
certificate, decrypts only temporary game inputs and runs:

1. Godot 4.8 import and Compatibility self-tests at two phone resolutions.
2. Four-ABI AAB export, final signing and package/version/16 KB checks.
3. Universal APK generation and an independent `apksigner` certificate check.

Successful runs publish **only** signed APK/AAB files, SHA-256 hashes and bounded
validation JSON. Source, store content, signing files and raw build/test logs
are never artifacts and never public log output, even when a build fails.
Signing does not run on pull-request events; a same-repository `build/**` push
provides the signed build for review.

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

## Pages and historical exposure

GitHub Pages is served separately from **`gh-pages:/`** at
<https://tapiwamakandigona.github.io/pyregrove-ci/>. This builder does not deploy,
modify or delete that branch.

Removing readable source/listing files from the current tree is **not a history
purge**. Earlier commits, `sync/wild-trails-45`, old version tags and historical
pull-request refs still expose older source and store materials. The retained
Pages site also publishes an older compiled web game and its assets.
No branches, tags or historical commits are deleted or rewritten here.
No Play upload, repository merge or promotion happens automatically.
An APK necessarily contains executable game code/assets; this is private source
transport, not a reverse-engineering guarantee.
