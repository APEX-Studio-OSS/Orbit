# Orbit Security Policy

**Report vulnerabilities privately.** Use [GitHub private vulnerability reporting](https://github.com/APEX-Studio-OSS/Orbit/security/advisories/new) or email [support@apexstudiooss.com](mailto:support@apexstudiooss.com?subject=Orbit%20security%20report) with the subject **Orbit security report**. Keep sensitive details out of public issues, discussions and pull requests.

## What to include

- The version and build from **Settings → About**, Android version and installation source. For a source build, include the commit if known.
- What Orbit should have protected, what happened and what access was needed.
- The shortest steps that show the problem using a new practice database and fictional data.

Test only on devices and data you own or have permission to use. Stop if testing could expose someone else’s information or cause further loss. Never send real databases, private SQL history, recovery files, signing keys, passwords or tokens. If sensitive evidence is essential, describe it first so we can agree on how to exchange it.

## Supported versions and scope

We prioritise the latest supported Android release and the current source on `main`. Reports about older versions are welcome, especially if they affect existing data or upgrades. We cannot promise fixes for every older release.

We review unintended access across databases, exposure of saved results or profile images, bypasses of SQL restrictions and suspected release tampering. If an [APK checksum](README.md#install-and-update) differs, stop the installation and include the release URL, filename and hashes in your private report.

## Response

APEX Studio reviews reports on a best-effort basis. We may ask for a smaller example, identify affected versions and discuss a fix or workaround. Please coordinate disclosure with us so users have time to protect their work.

For ordinary bugs, see [Contributing to Orbit](CONTRIBUTING.md). For questions about personal data, see the [privacy policy](PRIVACY.md).
