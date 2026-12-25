# Orbit by APEX Studio

Orbit is an offline SQL practice app for Android 7.0 and later. Write a query in **SQL chat** or edit a row in **Design**. Both views use the same SQLite database on your device. You don’t need an account or a server.

[Orbit product page](https://apexstudiooss.com/store/orbit/) · [Install and update](#install-and-update) · [Product guide](docs/product.md) · [Help and support](https://apexstudiooss.com/store/orbit/support/)

## Practice SQL

- Run one statement at a time, see the result below it and get local guidance when a query fails.
- Create tables, connect columns and edit rows in **Design**. Undo or redo pending changes before saving.
- Switch databases, search chats and resume drafts. Track daily or weekly practice in **Settings → Activity**.

## Install and update

**Use [Google Play](https://play.google.com/store/apps/details?id=com.orbit.apex) when available.** Orbit is in closed testing. If you’re enrolled, sign in with the Google account you used to join.

For a direct install, download the [APK](https://github.com/APEX-Studio-OSS/Orbit/releases/download/v1.0.0/Orbit-v1.0.0.apk) and [SHA-256 checksum](https://github.com/APEX-Studio-OSS/Orbit/releases/download/v1.0.0/Orbit-v1.0.0.sha256) from the original [GitHub release of Orbit 1.0.0](https://github.com/APEX-Studio-OSS/Orbit/releases/tag/v1.0.0) (Build 12). In PowerShell, run these commands in the download folder.

```powershell
(Get-FileHash .\Orbit-v1.0.0.apk).Hash
Get-Content .\Orbit-v1.0.0.sha256
```

Install the APK only if the full hash matches the first value in the checksum file, ignoring letter case.

**Update from the same source.** If Android blocks an update, [contact support](https://apexstudiooss.com/store/orbit/support/) before uninstalling or clearing storage.

## Privacy and data loss

Orbit keeps databases, chats, drafts, saved results, activity and optional profile details in Android’s private app storage. Deleting a chat leaves saved database changes in place.

**Clearing storage, uninstalling Orbit or losing your device can erase your only copy.** Orbit has no cloud sync or backup export and excludes app data from Android backup and device transfer. APEX Studio has no server copy to restore.

[Repository privacy policy](PRIVACY.md) · [Website privacy policy](https://apexstudiooss.com/store/orbit/privacy/) · [Terms and conditions](https://apexstudiooss.com/store/orbit/terms/)

## Windows development setup

The [current source](pubspec.yaml) is **1.0.0+13 (Build 13)**. With Flutter 3.44.8 and the Android SDK installed, run these commands from the project root on Windows x64.

```powershell
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

See the [architecture guide](docs/architecture.md) for the [toolchain and Android build steps](docs/architecture.md#windows-development-setup) and [additional tests](docs/architecture.md#test-boundaries).

## Support and maintenance

Email [support@apexstudiooss.com](mailto:support@apexstudiooss.com?subject=Orbit%20support) for help. [Report a bug or suggest a feature](https://github.com/APEX-Studio-OSS/Orbit/issues/new/choose) using fictional data. [Report security concerns privately](SECURITY.md).

APEX Studio maintains Orbit and publishes official releases. We do not accept external patches or pull requests. Orbit’s original source and documentation are licensed under the [Apache License 2.0](LICENSE).

[Contributing](CONTRIBUTING.md) · [Code of conduct](CODE_OF_CONDUCT.md) · [Changelog](CHANGELOG.md) · [Notices](NOTICE)
