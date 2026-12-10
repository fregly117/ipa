# AutoDrive

Tesla-inspired, independent iPhone dashboard built with SwiftUI. This is NOT Apple CarPlay and does not project onto a vehicle's CarPlay display.

## Build in GitHub Actions
Open **Actions → AutoDrive iOS IPA → Run workflow**. The workflow builds on a GitHub-hosted macOS runner and uploads an IPA artifact.

### Unsigned build
If signing secrets are absent, the workflow uploads `AutoDrive-unsigned.ipa`. It is useful as a build artifact but **cannot be installed on an iPhone** until signed.

### Installable development IPA
Add these repository Actions secrets under Settings → Secrets and variables → Actions:
- `IOS_CERTIFICATE_BASE64`: base64 of an Apple Development .p12 certificate (including private key)
- `IOS_CERTIFICATE_PASSWORD`: password used to export the .p12
- `IOS_PROVISIONING_PROFILE_BASE64`: base64 of a development provisioning profile that includes the target iPhone UDID and the app bundle ID
- `APPLE_TEAM_ID`: Apple Developer Team ID
- `KEYCHAIN_PASSWORD`: a temporary password for the CI keychain

Bundle ID: `com.example.AutoDrive`. The provisioning profile and certificate must match the same Apple Developer team. Never put certificates, passwords, or profiles in the repository or in chat.

## Features in this starter
- Premium dark dashboard and tab navigation
- MapKit map with user-location annotation
- iPhone microphone and Turkish Speech recognition
- AVAudioSession routing for compatible AUX/USB audio paths
- Basic system music controls

## Limitations
- AUX is not a direct software port: connect a compatible USB-C audio adapter/cable to the car AUX input. iOS controls the active audio route.
- This is an independent app on the iPhone screen, not an authorized CarPlay app.
- Navigation currently shows the map and location annotation; route search, turn-by-turn guidance and spoken directions remain to be implemented.
- Music controls use the system music player and do not provide full third-party Spotify control.
- Call, message, Siri and full driving-safe workflows require additional platform APIs and permissions.
