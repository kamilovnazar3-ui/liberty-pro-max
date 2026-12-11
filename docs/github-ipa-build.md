# Building a signed iOS IPA on GitHub Actions

The **Build signed iOS IPA** workflow packages the real iOS app and uploads
`LibertyProMax.ipa` as the `Liberty-Pro-Max-iOS-IPA` workflow artifact.

This project generates part of the game runtime from the user's own GTA IV
1.0.8.0 installation. The game files are not stored in GitHub and are not
downloaded by this workflow. For that reason, the build runs on a private,
Apple-Silicon macOS self-hosted runner that already has access to the game.

## One-time GitHub setup

1. Add a private self-hosted GitHub Actions runner to this repository. It
   must be an Apple-Silicon Mac with Xcode selected in `xcode-select`,
   Homebrew, and the labels `self-hosted`, `macOS`, and `ARM64`.
2. On that Mac, keep a legally obtained GTA IV 1.0.8.0 installation available
   to the runner account. Set the repository Actions variable
   `GTAIV_GAME_DIR` to its absolute path (the folder containing
   `GTAIV.exe`). The workflow verifies the executable's version/hash via
   `tools/lift.sh`.
3. Create a development signing certificate and an iOS provisioning profile
   for the app's bundle identifier. The profile must include the capabilities
   declared in `port/ios/LibertyProMax.entitlements`.
4. Add these repository Actions secrets:
   - `APPLE_CERTIFICATE_P12_BASE64`: base64-encoded .p12 signing certificate.
   - `APPLE_CERTIFICATE_PASSWORD`: password used to export that .p12.
   - `IOS_PROVISIONING_PROFILE_BASE64`: base64-encoded
     `.mobileprovision` profile.
5. Keep the runner private and restrict who can edit workflows or start
   privileged runs. Signing material is imported into a temporary keychain
   and removed after the job.

To encode files on macOS, use `base64 -i certificate.p12 | tr -d '\n'`
and `base64 -i profile.mobileprovision | tr -d '\n'`, then add the
resulting strings as GitHub secrets. Never commit certificates, profiles,
game files, or their contents to the repository.

## Run it

Open **Actions → Build signed iOS IPA → Run workflow** and select the
`xbox-controller-ci` branch. The workflow builds the lifter, translates the
local game executable, builds the iOS dependencies and app, signs it, and
uploads the IPA. Download it from the completed run's **Artifacts** section.

A successful syntax-check job is not an IPA build. The IPA workflow is a
separate manual job and will fail early with a clear message if the runner,
game folder, certificate, or provisioning profile is not configured.
