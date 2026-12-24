# Orbit Security Policy

If you believe a flaw in Orbit could expose private data, bypass a protection or compromise an official build, **report it privately**. Please keep the details out of public issues, discussions and pull requests.

## Report a vulnerability

GitHub private vulnerability reporting is enabled for Orbit. [Report a vulnerability privately on GitHub](https://github.com/APEX-Studio-OSS/Orbit/security/advisories/new) or email [support@apexstudiooss.com](mailto:support@apexstudiooss.com?subject=Orbit%20security%20report) with the subject **Orbit security report**.

Start with a short description and include the following details where safe.

- The Orbit version and build number, Android version and where you obtained the app. For a source build, include the commit if known.
- What an attacker or another user would need to do, and what access they would need.
- What you expected Orbit to protect and what you observed.
- The smallest set of steps that reproduces the issue with a new practice database and fictional data.

Never send real databases, private SQL history, recovery files, signing keys, passwords or access tokens. If sensitive evidence is essential, describe it first so we can agree on how to exchange it.

## What we review

We prioritise the latest supported Android release and the current source on `main`. The original [GitHub release of Orbit v1.0.0](https://github.com/APEX-Studio-OSS/Orbit/releases/tag/v1.0.0) is Build 12. For Google Play and GitHub installations, check **Settings → About** for the installed build number.

Reports about older versions are welcome, especially if the issue could affect existing data or an upgrade. We do not promise fixes for every older release.

Examples include unintended access across databases, disclosure through saved results or profile images, bypasses of SQL restrictions, and suspected tampering with a release. Please test only on devices and data you own or have permission to use. Stop if testing could expose someone else's data or cause further loss.

## What happens next

APEX Studio reviews reports on a best-effort basis. We may ask for a smaller example, assess which versions are affected and discuss a fix or workaround. Please coordinate publication with us so users have a chance to protect their work.

For ordinary bugs that can be described safely in public, see [Contributing to Orbit](CONTRIBUTING.md). For questions about personal data, see the [privacy policy](PRIVACY.md).
