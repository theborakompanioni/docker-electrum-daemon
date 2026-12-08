# This justfile requires https://github.com/casey/just

# Load environment variables from `.env` file.
set dotenv-load
# Fail the script if the env file is not found.
set dotenv-required

project_dir := justfile_directory()
git_commit := `git rev-parse --short HEAD`
docker_tag := "${ELECTRUM_VERSION}"
gpg_keys_dir := project_dir / "contrib" / "pubkeys"
gpg_keys_base_url := "https://raw.githubusercontent.com/spesmilo/electrum/master/pubkeys"
hadolint_image := "hadolint/hadolint:v2.16.1-alpine@sha256:852e4609764fec1b365d00938c39b88e985ed0cee41232a0a7650806f785965c"
shellcheck_image := "koalaman/shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149"

# print available targets
[group("project-agnostic")]
default:
  @just --list --justfile {{justfile()}}

# evaluate and print all just variables
[group("project-agnostic")]
evaluate:
  @just --evaluate

# print system information such as OS and architecture
[group("project-agnostic")]
system-info:
  @echo "architecture: {{arch()}}"
  @echo "os: {{os()}}"
  @echo "os family: {{os_family()}}"


# create a docker image (no cache)
[group("docker")]
docker-build-no-cache:
  @just build `date -u +"%Y-%m-%dT%H:%M:%SZ"` --no-cache

alias build := docker-build

# create a docker image
[group("docker")]
docker-build build_date='1970-01-01T00:00:00Z' *args='':
  @docker build \
    --build-arg BUILD_DATE={{build_date}} \
    --build-arg ELECTRUM_VERSION=${ELECTRUM_VERSION} \
    --build-arg ELECTRUM_CHECKSUM_SHA512=${ELECTRUM_CHECKSUM_SHA512} \
    --build-arg ELECTRUM_GPG_VERIFY=${ELECTRUM_GPG_VERIFY:-false} \
    --build-arg VCS_REF="{{git_commit}}" \
    {{args}} \
    --tag "${DOCKER_IMAGE_NAME}:{{docker_tag}}" .

# lint Dockerfile
[group("lint")]
docker-lint:
  @docker run --rm -i --volume "{{project_dir}}/.hadolint.yaml:/hadolint.yaml:ro,z" {{hadolint_image}} \
    hadolint --config /hadolint.yaml - < "./Dockerfile"

# lint shell scripts
[group("lint")]
shell-lint:
  @docker run --rm --volume "{{project_dir}}:/mnt:ro,z" {{shellcheck_image}} docker-entrypoint.sh test/*.sh contrib/*.sh

# lint Dockerfile and shell scripts
[group("lint")]
lint: docker-lint shell-lint

# run all tests (build the image first, e.g. with `just build`)
[group("test")]
test: test-smoke test-build-verification

# run smoke tests against the built docker image
[group("test")]
test-smoke:
  @test/smoke-test.sh "${DOCKER_IMAGE_NAME}:{{docker_tag}}" "${ELECTRUM_VERSION}"

# verify the build fails for a wrong checksum or an untrusted signature
[group("test")]
test-build-verification:
  @test/build-verification-test.sh "${ELECTRUM_VERSION}" "${ELECTRUM_CHECKSUM_SHA512}"

# size of the docker image
[group("docker")]
docker-image-size:
  @docker images "$DOCKER_IMAGE_NAME"

[group("docker")]
docker-tag:
  docker tag "${DOCKER_IMAGE_NAME}:{{docker_tag}}" "${DOCKER_IMAGE_NAME}:latest"

# run the docker image
[group("docker")]
docker-run network=env('ELECTRUM_NETWORK'):
  @echo "Running container from docker image with network '{{network}}'..."
  @docker run \
    --rm \
    --name electrum-daemon \
    --publish "127.0.0.1:${ELECTRUM_RPCPORT}:${ELECTRUM_RPCPORT}" \
    --env ELECTRUM_NETWORK={{network}} \
    --env ELECTRUM_RPCPORT=${ELECTRUM_RPCPORT} \
    "${DOCKER_IMAGE_NAME}:{{docker_tag}}"

# run the docker image against mainnet
[group("docker")]
docker-run-mainnet:
  @just docker-run mainnet

# run the docker image and start shell
[group("docker")]
docker-run-shell:
  @echo "Running container from docker image with shell..."
  @docker run \
    --rm \
    --entrypoint="/bin/ash" \
    -it "${DOCKER_IMAGE_NAME}:{{docker_tag}}"

[group("docker")]
docker-compose-up profile='regtest' *args='':
  @docker compose --profile {{profile}} up --build {{args}}

[group("docker")]
docker-compose-up-dry-run profile='regtest':
  DRY_RUN=true just docker-compose-up {{profile}}

[group("docker")]
docker-compose-exec profile='regtest' *args='help':
  @docker compose exec electrum-{{profile}} electrum --{{profile}} {{args}}

[group("docker")]
docker-compose-exec-getinfo profile='regtest':
  @just docker-compose-exec {{profile}} getinfo

[group("docker")]
docker-compose-exec-makeseed profile='regtest':
  @just docker-compose-exec {{profile}} make_seed

[group("docker")]
docker-compose-exec-createwallet profile='regtest':
  @just docker-compose-exec {{profile}} create -w wallet-{{datetime_utc('%F-%s')}}

[group("docker")]
docker-compose-run-shell profile='regtest':
  @docker compose exec -it electrum-{{profile}} ash

[group("docker")]
docker-compose-up-mainnet:
  just docker-compose-up mainnet

[group("development")]
info:
  @echo "Docker Image: ${DOCKER_IMAGE_NAME}:{{docker_tag}}"
  @echo "Electrum Version: ${ELECTRUM_VERSION}"

# update GPG public keys of all Electrum maintainers
[group("development")]
gpg-update-keys:
  @echo "Updating GPG keys in {{gpg_keys_dir}} ..."
  @mkdir -p "{{gpg_keys_dir}}"
  @curl -fsSL "https://api.github.com/repos/spesmilo/electrum/contents/pubkeys" \
    | grep -oP '"name"\s*:\s*"\K[^"]+\.asc' \
    | while read -r key; do \
        echo "Downloading $key ..."; \
        curl -fsSL "{{gpg_keys_base_url}}/$key" -o "{{gpg_keys_dir}}/$key"; \
      done
  @echo "Keys updated:"
  @gpg --show-keys "{{gpg_keys_dir}}"/*.asc 2>&1 | grep -E '^(pub|uid)'

# verify electrum release hash
[group("development")]
electrum-binary-verify-hash version=env('ELECTRUM_VERSION') sha512_hash=env('ELECTRUM_CHECKSUM_SHA512'):
  @[ "{{sha512_hash}}  Electrum-{{version}}.tar.gz" = "$(sha512sum Electrum-{{version}}.tar.gz)" ] \
    && echo "************************** SHA 512 Checksum OK **************************"

# download Electrum release
[group("development")]
electrum-binary-download version=env('ELECTRUM_VERSION'):
  @if [ -e "Electrum-{{version}}.tar.gz" ]; then \
    echo "File Electrum-{{version}}.tar.gz already exists"; \
  else \
    wget "https://download.electrum.org/{{version}}/Electrum-{{version}}.tar.gz"; \
  fi

# download and verify Electrum release
[group("development")]
electrum-binary-download-and-verify version=env('ELECTRUM_VERSION') sha512_hash=env('ELECTRUM_CHECKSUM_SHA512'):
  @just electrum-binary-download {{version}} \
    && just electrum-binary-verify-hash {{version}} {{sha512_hash}}

# update electrum in .env to the latest (or given) release, after verifying its signature
[group("release")]
electrum-update *version='':
  @contrib/update-electrum.sh {{version}}

# prepare a release: create branch release/v<version> with the changelog commit (version defaults to ELECTRUM_VERSION)
[group("release")]
release *args='':
  @contrib/release.sh {{args}}
