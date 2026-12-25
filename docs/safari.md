# Safari distribution

The existing GitHub download is an ad-hoc signed macOS ZIP. The separate
App Store job signs the application and Safari extension, verifies the runtime
resources and bundle versions, then exports a signed installer. A manual
**Release** run only exports the installer. It does not publish a GitHub
release or upload to Apple.

## GitHub environment setup

Use the `safari-app-store` environment restricted to the `main` branch and
`v*` tags. Restrict creation of release tags to trusted maintainers. Set the
`APPLE_TEAM_ID` environment variable and these environment secrets.

| Secret | Contents |
| --- | --- |
| `APPLE_CERTIFICATE_P12_BASE64` | Base64-encoded, password-protected PKCS#12 containing the appropriate certificate(s) and private key(s) |
| `APPLE_CERTIFICATE_PASSWORD` | Password for that PKCS#12 |

For `safari-app-store`, the PKCS#12 must include an **Apple Distribution** identity
and a **Mac Installer Distribution** identity (shown in Keychain as
`3rd Party Mac Developer Installer`). Register the following explicit identifiers
in the Apple developer account and create Mac App Store distribution profiles:

| Secret | Profile's bundle identifier |
| --- | --- |
| `APPLE_APP_PROFILE_BASE64` | `com.gormanity.smart-seek` |
| `APPLE_EXTENSION_PROFILE_BASE64` | `com.gormanity.smart-seek.Extension` |

Encode the downloaded `.provisionprofile` files as base64. Profiles must match
the team and distribution certificate. Create an App Store Connect app record
using the app identifier before uploading. The App Store path does not use the
notarization API key; Apple performs its own checks on store submissions.

## Automated App Store releases

Configure the [signing environment](https://github.com/gormanity/smart-seek-extension/settings/environments)
with a dedicated App Store Connect team API key. Use the App Manager role for
review submission. Store its key ID, issuer UUID and base64-encoded private
`.p8` contents in `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_BASE64` respectively.
Keep the key separate from notarization credentials. Complete the app record,
agreements, privacy, export compliance and review information in App Store
Connect. Automation does not answer legal questions.

1. Test the manual export first. Download the signed package from workflow artifacts.
2. Set the [repository variable](https://github.com/gormanity/smart-seek-extension/settings/variables/actions)
   `SAFARI_STORE_ENABLED=true` for new `vX.Y.Z` tag releases. By default the
   workflow uploads through Fastlane, waits up to 30 minutes for Apple's
   processing and verifies the matching macOS version and build. No review
   request is sent in this mode.
3. Set `SAFARI_STORE_MODE=submit` to additionally request App Review for that
   exact build. Apple controls approval. Configure release timing in App Store
   Connect. Use `upload` to return to upload only or disable the job by setting
   `SAFARI_STORE_ENABLED=false`.

For review mode, commit approved Fastlane metadata under
`fastlane/releases/1.2.3/metadata/en-US/` for version 1.2.3. Use
`release_notes.txt` for What's New and optionally `description.txt` for copy.
Optional screenshots belong under `fastlane/releases/1.2.3/screenshots/en-US/`.
Only supply approved assets. Missing directories skip the associated updates.
Prepare any required fields directly in App Store Connect if omitted. See
[Fastlane deliver](https://docs.fastlane.tools/actions/deliver/).

The build number is 123 plus the Release workflow run number so that it
exceeds the first manual build (123). Existing GitHub releases skip the job.

Commit approved metadata, including release notes for updates, before tagging.
The workflow reads only the tagged files.

If an earlier macOS version is waiting for review, the new build can upload,
but submission stops. The workflow never withdraws a review or renames a
different draft. Wait for the previous version to be released or resolve the
conflict in App Store Connect. Then use **Re-run jobs** on the failed Safari
App Store job in the original Release run. Rerunning the entire workflow may
skip store jobs because the GitHub release already exists.

On a retry, the job can reuse the original run's exact version and build number.
It checks Apple's build ID before reporting an existing review as successful.
If an unrelated draft or partially completed submission remains, inspect it
in App Store Connect before retrying. A new binary requires a new release.
Run `ruby scripts/test_safari.rb` for offline checks.

