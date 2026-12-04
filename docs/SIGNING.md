# Signing and notarization

Glance releases are currently **ad-hoc signed**. They work, but macOS Gatekeeper blocks them on first launch,
and users have to approve them in System Settings › Privacy & Security. Signing with a Developer ID and
notarizing with Apple removes that step. It is also a requirement for the official Homebrew cask repository.

The build is ready for it: once the steps below are done, a release is still a single command.

## One-time setup (M2L Product Studio)

1. **Join the Apple Developer Program as an organization** at <https://developer.apple.com/programs/enroll/>.
   - It costs US$ 99 per year.
   - Organization enrollment needs a D-U-N-S number for the company, which Apple can help you look up.
   - This makes the certificate show "M2L Product Studio" instead of a person's name.
2. **Create a Developer ID Application certificate.**
   - In Keychain Access, choose Certificate Assistant › Request a Certificate From a Certificate Authority and save the request to disk.
   - At <https://developer.apple.com/account/resources/certificates>, create a **Developer ID Application** certificate from that request.
   - Download the certificate and double-click it to add it to the login keychain.
   - Check that it's there:
     ```bash
     security find-identity -v -p codesigning
     ```
     It should list `Developer ID Application: M2L Product Studio (TEAMID)`.
3. **Store notary credentials in the keychain.** Use an app-specific password from <https://account.apple.com>, or an App Store Connect API key:
   ```bash
   xcrun notarytool store-credentials m2l-notary \
     --apple-id "<apple id email>" --team-id "<TEAMID>" --password "<app-specific password>"
   ```

## Releasing a notarized build

```bash
make release \
  DEVELOPER_ID="Developer ID Application: M2L Product Studio (TEAMID)" \
  NOTARY_PROFILE=m2l-notary
```

What happens:

1. The app is signed with the Developer ID, with the hardened runtime and a secure timestamp.
2. It is sent to Apple's notary service; the command waits for the result.
3. The notarization ticket is stapled to the app, and Gatekeeper's verdict is printed.
4. The release is published. Because the build is notarized:
   - the release notes leave out the "Open Anyway" instructions;
   - `scripts/release.sh` removes the `caveats` block from the Homebrew cask.

To try signing and notarization without publishing anything, run `make notarize` with the same variables.

## Official Homebrew cask (homebrew/cask)

Notarization covers Homebrew's technical requirement for the official repository. Homebrew also asks for
notability: at least 75 GitHub stars, or 225 when the owner submits the cask, and a repository older than
30 days. When Glance gets there, a cask can be submitted to `Homebrew/homebrew-cask` and users won't need
the tap or `brew trust` anymore.
