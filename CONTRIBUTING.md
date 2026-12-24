# Contributing to Orbit

APEX Studio welcomes bug reports and feature suggestions. Only APEX Studio maintainers make changes to the official Orbit repository and publish Android releases. We do not accept external pull requests or patches.

You can use, modify and distribute your own copy under the [Apache License 2.0](LICENSE). The maintainer policy applies only to the official repository.

## Choose the right channel

| What you found | Where to start |
| --- | --- |
| A bug you can reproduce with fictional data | Open **Issues → New issue → Bug Report**. |
| A change that would improve a task | Choose **Feature Request** and describe the task. |
| A possible security or privacy vulnerability | Follow the [private reporting instructions](SECURITY.md). |
| A question about your personal data | Use the contact in the [privacy policy](PRIVACY.md). |
| Harassment or another conduct concern | Follow the [code of conduct](CODE_OF_CONDUCT.md). |

Search existing issues before opening another one. If someone has reported the same problem, add any new reproduction steps or version details to that issue.

## Report a bug

Include your Orbit version and build number, Android version, device model and the screen where the problem occurred. Describe the shortest sequence that shows the problem, what you expected and what happened instead.

If a value looks different in SQL and Design, try a small example in a new practice database. Run each statement separately.

```sql
CREATE TABLE books (id INTEGER PRIMARY KEY, title TEXT);
INSERT INTO books (id, title) VALUES (1, 'River');
SELECT id, title FROM books;
```

The query should return one row with the ID `1` and the title `River`. Describe what appeared in each view. If your issue involves lost work, avoid repeating any action that might erase more data.

**Protect your privacy.** Use fictional names and values. Keep real databases, private queries, profiles, recovery files, credentials and unedited logs out of public reports. Check screenshots for personal information, including notifications and keyboard suggestions.

## Suggest a feature

Describe one task, what gets in the way and how the change would help. Mention any workaround you have tried. An example of the outcome you want is enough. You do not need to submit code or a mockup.

## For APEX Studio maintainers

Use the [project setup instructions](README.md), [product guide](docs/product.md) and [architecture guide](docs/architecture.md) when reviewing a change.

- Check how the change affects offline use, SQL results, saved work and recovery. Test with synthetic data.
- Review dependency and native library changes together with their locks, verification records and [third-party notices](NOTICE).
- Run the relevant checks for the affected paths. Record what was verified and which checks still need a device or a signed build.
- Update the [changelog](CHANGELOG.md) for user-visible changes. Keep signing material, local settings and release binaries outside the source tree.
