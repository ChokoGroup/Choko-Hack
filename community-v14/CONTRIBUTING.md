# Submitting the community update

The baseline is [Choko Hack v13.3.0](https://github.com/ChokoGroup/Choko-Hack/releases/tag/v13.3.0), currently the same commit as the upstream `main` inspected for this package. The two practical routes are a community companion release or integration into official Choko. A standalone source repository gives testers a place to review all features while the maintainers decide how much they want upstream.

1. Create a new GitHub repository named `CHA-Community-Update`. Start private if you want to review the contents with a tester first. Push only this project's reviewed source tree.
2. Once ready for external review, open a discussion in [Choko Hack Discussions](https://github.com/ChokoGroup/Choko-Hack/discussions) or use the maintainer's preferred channel. [SUBMISSION-DRAFT.md](docs/SUBMISSION-DRAFT.md) is a prepared introduction. Ask whether they prefer keeping it as a companion or reviewing it as smaller pull requests.
3. If they want integration, click **Fork** on ChokoGroup/Choko-Hack, branch from their current `main`, and apply the agreed changes in reviewable groups. Open a **draft pull request** into ChokoGroup/Choko-Hack, with the test results and the verified version boundaries. Rebase and retest if upstream has moved on. [GitHub fork guide](https://docs.github.com/en/pull-requests/how-tos/work-with-forks/fork-a-repo)
4. For a companion release, publish a tagged prerelease and attach the tested USB installer ZIP, its SHA‑256 checksum, install/undo instructions, and the supported-version table. Publish the read-only checker as a separate clearly named artifact. The [release checklist](docs/RELEASE.md) defines what needs to pass before a writable build is offered.

Suggested review sequence: USB preflight and migration, startup and input changes, native hooks and tags, then FEL safety and recovery. This makes each area easier to test while preserving feature parity in the eventual release.
