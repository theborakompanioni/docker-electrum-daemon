[![Build](https://github.com/theborakompanioni/docker-electrum-daemon/actions/workflows/build.yml/badge.svg)](https://github.com/theborakompanioni/docker-electrum-daemon/actions/workflows/build.yml)
[![GitHub Release](https://img.shields.io/github/release/theborakompanioni/docker-electrum-daemon.svg?maxAge=3600)](https://github.com/theborakompanioni/docker-electrum-daemon/releases/latest)
[![License](https://img.shields.io/github/license/theborakompanioni/docker-electrum-daemon.svg?maxAge=2592000)](https://github.com/theborakompanioni/docker-electrum-daemon/blob/master/LICENSE)

# docker-electrum-daemon

**Electrum client running as a daemon in docker container with JSON-RPC enabled.**

[Electrum client](https://electrum.org/) is a lightweight bitcoin wallet software that connects to Electrum servers, e.g. [ElectrumX](https://github.com/spesmilo/electrumx), [electrs](https://github.com/romanz/electrs), etc.

## Getting started

#### docker

Running with Docker:

```bash
docker run --rm --name electrum-daemon \
    --env ELECTRUM_NETWORK=regtest \
    --publish 127.0.0.1:7000:7000 \
    --volume ./.data:/home/electrum/.electrum \
    ghcr.io/theborakompanioni/electrum-daemon
```
```bash
docker exec -it electrum-daemon electrum --regtest getinfo
{
    "auto_connect": true,
    "blockchain_height": 505136,
    "connected": true,
    "fee_per_kb": 427171,
    "path": "/home/electrum/.electrum",
    "server": "us01.hamster.science",
    "server_height": 505136,
    "spv_nodes": 10,
    "version": "4.5.8"
}

docker exec -it electrum-daemon electrum --regtest create
docker exec -it electrum-daemon electrum --regtest load_wallet
docker exec -it electrum-daemon electrum --regtest list_wallets
[
    {
        "path": "/home/electrum/.electrum/regtest/wallets/default_wallet",
        "synchronized": false,
        "unlocked": false
    }
]
```

##### Inspecting the container
```
docker run --rm --entrypoint="/bin/ash" -it theborakompanioni/electrum-daemon
```

#### docker-compose

[docker-compose.yml](https://github.com/theborakompanioni/docker-electrum-daemon/blob/master/docker-compose.yml) to see minimal working setup. When running in production, you can use this as a guide.

```bash
docker compose --profile regtest up
docker compose exec electrum electrum --regtest getinfo
docker compose exec electrum electrum --regtest create
docker compose exec electrum electrum --regtest load_wallet
curl --data-binary '{"id":"1","method":"listaddresses"}' http://electrum:electrumz@localhost:7000
```

:exclamation:**Warning**:exclamation:

Always link electrum daemon to containers or bind to localhost directly and not expose `ELECTRUM_RPCPORT` port for security reasons.

## Development

Requires [just](https://github.com/casey/just), Docker (with BuildKit), Bash, curl and GnuPG. Releasing additionally needs git.

```bash
just build                    # build the image
just lint                     # lint Dockerfile and shell scripts
just test                     # run all tests
just test-smoke               # run smoke tests against the built image
just test-build-verification  # check the build fails for a wrong checksum or signature
just electrum-update          # update electrum to the latest release
just release                  # prepare a release (see below)
```

## Releasing

Releases are named after the Electrum version they contain (e.g. `4.8.4`). A release that only changes the image gets a fourth number (e.g. `4.8.4.1`).

1. **Update Electrum.** The [Update Electrum](.github/workflows/electrum-update.yml) workflow checks daily for new Electrum releases and opens a pull request that updates `.env` and `changelog.md`. To do it by hand, run `just electrum-update`. Either way, the update is only accepted if the release signature verifies against the keys in `contrib/pubkeys/`.
2. **Prepare the release** on an up-to-date `master`:
   ```bash
   just release --dry-run   # preview the changelog changes and release notes
   just release             # or e.g. `just release 4.8.4.1`
   ```
   This creates the branch `release/v<version>` with the commit `chore(release): v<version>`, which moves the `[Unreleased]` changelog entries into a new version section. Push the branch and open a pull request.
3. **Merge the release pull request**, then tag the merged commit with a signed tag and push it:
   ```bash
   git switch master && git pull --ff-only origin master
   git tag --sign 4.8.4 --message v4.8.4
   git push origin 4.8.4
   ```
   The [publish](.github/workflows/docker-build-and-publish.yml) workflow then runs all tests, publishes the multi-platform image (with provenance and SBOM attestations) to `ghcr.io` and creates the GitHub release from the changelog.

Pushing the tag is the only thing that triggers a release. Release tags are signed, so they can be checked with `git verify-tag 4.8.4`. To publish an existing tag again, run the publish workflow manually.

## API

* [Electrum protocol specs](http://docs.electrum.org/en/latest/protocol.html)
* [API related sources](https://github.com/spesmilo/electrum/blob/master/electrum/commands.py)

## License

The project is licensed under the MIT License. See [LICENSE](https://github.com/theborakompanioni/docker-electrum-daemon/blob/master/LICENSE) for details.
