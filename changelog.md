# Changelog
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [4.8.4] - 2026-12-08
### Added
- Smoke tests for all supported networks: daemon startup, config from environment, JSON-RPC authentication and graceful shutdown
- Smoke tests for the arm64 image in CI
- Tests that the build fails for a wrong checksum or an untrusted release signature
- Lint Dockerfile (hadolint) and shell scripts (shellcheck) in CI
- Warn on startup if `ELECTRUM_RPCPASSWORD` is the default `electrumz`
- Release automation: `just release` prepares a release pull request; pushing a signed tag of the merged commit publishes the image and creates the GitHub release
- Workflow that opens a pull request for new Electrum releases (`just electrum-update` to run it locally)
- Provenance and SBOM attestations for published images

### Changed
- Update electrum to v4.8.4
- Update python to v3.14.10
- Update alpine to v3.25.0
- Update cryptography to v50.0.2
- Update GPG key of Emzy (expiry extended to 2031-11-01)
- Only publish images if build, tests and lint pass
- Entrypoint fails if `ELECTRUM_RPCUSER` or `ELECTRUM_RPCPASSWORD` is empty, instead of silently falling back to generated credentials
- Run as numeric user `1000:1000`, so that e.g. Kubernetes `runAsNonRoot` can verify it
- Pass `ELECTRUM_GPG_VERIFY=true` explicitly in CI builds
- Publish images when a release tag is pushed (the tag trigger expected a `v` prefix that release tags do not have)
- Pre-releases (e.g. `4.6.0b1`) are no longer tagged as `latest`

### Fixed
- Entrypoint failed to start if `ELECTRUM_RPCUSER`, `ELECTRUM_RPCPASSWORD` or `ELECTRUM_CONFIG_*` values contained whitespace or glob characters
- Entrypoint silently skipped `ELECTRUM_CONFIG_*` values following a value of `-`

## [4.8.2] - 2026-09-13
### Changed
- Update electrum to v4.8.2

## [4.8.1] - 2026-08-13
### Changed
- Update python to v3.14.7
- Update electrum to v4.8.1

## [4.8.0] - 2026-07-30
### Changed
- Update python to v3.14.6
- Update electrum to v4.8.0

## [4.7.2] - 2026-04-10
### Changed
- Update python to v3.14.4
- Update electrum to v4.7.2

### Added
- Verify gpg signatures

## [4.6.2] - 2025-08-25
### Changed
- Update python to v3.13.7
- Update electrum to v4.6.2

## [4.6.1] - 2025-08-10
### Changed
- Update electrum to v4.6.1
- Update alpine to v3.22.1
- Update python to v3.13.6

## [4.6.0.1] - 2025-07-21
### Fixed
- Correctly use network flag for mainnet commands

## [4.6.0] - 2025-07-17
### Changed
- Update electrum to v4.6.0

## [4.6.0b1] - 2025-07-07
### Changed
- Update electrum to v4.6.0b1
- Ability to set config values via environment variables

## [4.5.8] - 2025-02-17
### Changed
- Reproducible builds
- Docker multi-stage setup for faster builds
- Use just as task runner
- Create directory structures for networks

Forked from [osminogin/docker-electrum-daemon@cd7e30e4](https://github.com/osminogin/docker-electrum-daemon/commit/cd7e30e402f48984e0271d34d2d552a3d3989c9d).


[Unreleased]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.8.4...HEAD
[4.8.4]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.8.2...4.8.4
[4.8.2]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.8.1...4.8.2
[4.8.1]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.8.0...4.8.1
[4.8.0]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.7.2...4.8.0
[4.7.2]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.6.2...4.7.2
[4.6.2]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.6.1...4.6.2
[4.6.1]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.6.0.1...4.6.1
[4.6.0.1]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.6.0...4.6.0.1
[4.6.0]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.6.0b1...4.6.0
[4.6.0b1]: https://github.com/theborakompanioni/docker-electrum-daemon/compare/4.5.8...4.6.0b1
[4.5.8]: https://github.com/theborakompanioni/docker-electrum-daemon/releases/tag/4.5.8
