# Contributing to Orbit

Anyone can report bugs or suggest features. Only APEX Studio maintainers change the official repository and publish releases. We do not accept external pull requests or patches. You can use, modify and redistribute your own copy under the [Apache License 2.0](LICENSE).

## Where to send feedback

| Topic | Where to start |
| --- | --- |
| Installation, updates or missing work | Visit [Orbit Help and Support](https://apexstudiooss.com/store/orbit/support/) or email [support@apexstudiooss.com](mailto:support@apexstudiooss.com?subject=Orbit%20support). |
| A bug or feature idea | Search [existing issues](https://github.com/APEX-Studio-OSS/Orbit/issues) before opening a [bug report](https://github.com/APEX-Studio-OSS/Orbit/issues/new?template=bug_report.yml) or [feature request](https://github.com/APEX-Studio-OSS/Orbit/issues/new?template=feature_request.yml). |
| A suspected vulnerability or data exposure | Follow the [private reporting instructions](SECURITY.md). |
| Questions about personal data | See the [privacy policy](PRIVACY.md#when-you-contact-apex-studio). |
| Harassment or other conduct concerns | Follow the [code of conduct](CODE_OF_CONDUCT.md#report-a-concern). |

## Public issues

**Use fictional data.** Leave out real databases, private queries, profile details, recovery files, credentials and unedited logs. Check screenshots for notifications and keyboard suggestions.

- **Bug reports** should include the version and build from **Settings → About**, installation source, Android version and device model. Describe the shortest steps, what you expected and what happened. If SQL chat and Design disagree, describe what each showed. Stop if repeating a step could erase more work.
- **Feature requests** should describe one task, what gets in the way, the result you want and any workaround you use.

## For APEX Studio maintainers

- Follow the [setup instructions](docs/architecture.md#windows-development-setup). Check the [product guide](docs/product.md) and test offline use, SQL results, saved work and recovery with synthetic data.
- Review dependency and native library changes with their locks, verification records and [third-party notices](NOTICE). Keep signing material, local settings and release binaries out of Git.
- Run the [relevant checks](docs/architecture.md#test-boundaries) and record any remaining device or signed-build tests. Check documentation links and issue forms. Update the [changelog](CHANGELOG.md) for user-visible changes.
