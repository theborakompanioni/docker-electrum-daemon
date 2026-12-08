FROM alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc AS base
ARG ELECTRUM_VERSION
ARG ELECTRUM_CHECKSUM_SHA512
ARG ELECTRUM_GPG_VERIFY

RUN apk --no-cache add --update ca-certificates openssl wget gnupg && update-ca-certificates

RUN wget --progress=dot:giga "https://download.electrum.org/${ELECTRUM_VERSION}/Electrum-${ELECTRUM_VERSION}.tar.gz" \
    && [ "${ELECTRUM_CHECKSUM_SHA512}  Electrum-${ELECTRUM_VERSION}.tar.gz" = "$(sha512sum Electrum-${ELECTRUM_VERSION}.tar.gz)" ] \
    && echo "************************** SHA 512 Checksum OK **************************"

COPY contrib/pubkeys/*.asc /tmp/pubkeys/

RUN if [ "${ELECTRUM_GPG_VERIFY}" = "false" ]; then \
      echo "GPG signature verification skipped (ELECTRUM_GPG_VERIFY=false)"; \
    else \
      find /tmp/pubkeys -iname '*.asc' -exec gpg --import "{}" \; \
      && wget --progress=dot:giga "https://download.electrum.org/${ELECTRUM_VERSION}/Electrum-${ELECTRUM_VERSION}.tar.gz.asc" \
      && gpg --verify "Electrum-${ELECTRUM_VERSION}.tar.gz.asc" "Electrum-${ELECTRUM_VERSION}.tar.gz" \
      && echo "************************** GPG Signature OK **************************" \
      && rm -rf "Electrum-${ELECTRUM_VERSION}.tar.gz.asc" /tmp/pubkeys/; \
    fi

FROM python:3.14.10-alpine3.25@sha256:d5fe583f72c4f47abe7ba4c360cf54c02173371c090d1fd65d4a50e51e809fba AS builder

ARG BUILD_DATE
ARG VCS_REF
ARG ELECTRUM_VERSION
LABEL maintainer="theborakompanioni+github@gmail.com" \
	org.label-schema.vendor="theborakompanioni" \
	org.label-schema.build-date="${BUILD_DATE}" \
	org.label-schema.name="Electrum wallet (RPC enabled)" \
	org.label-schema.description="Electrum wallet with JSON-RPC enabled (daemon mode)" \
	org.label-schema.version="${ELECTRUM_VERSION}" \
	org.label-schema.vcs-ref="${VCS_REF}" \
	org.label-schema.vcs-url="https://github.com/theborakompanioni/docker-electrum-daemon" \
	org.label-schema.usage="https://github.com/theborakompanioni/docker-electrum-daemon#getting-started" \
	org.label-schema.license="MIT" \
	org.label-schema.url="https://electrum.org" \
	org.label-schema.docker.cmd='docker run --name electrum-daemon --publish 127.0.0.1:7000:7000 --volume ./.data:/home/electrum/.electrum theborakompanioni/electrum-daemon' \
	org.label-schema.schema-version="1.0"

ENV DRY_RUN=false
ENV ELECTRUM_NETWORK=mainnet
ENV ELECTRUM_RPCUSER=electrum
# Well-known default for local development, meant to be overridden at runtime.
# hadolint ignore=DL3064
ENV ELECTRUM_RPCPASSWORD=electrumz
ENV ELECTRUM_RPCPORT=7000

ENV ELECTRUM_CONFIG_CHECK_UPDATES=false
ENV ELECTRUM_CONFIG_LOG_TO_FILE=false
ENV ELECTRUM_CONFIG_AUTO_CONNECT=true
ENV ELECTRUM_CONFIG_USE_EXCHANGE_RATE=false
ENV ELECTRUM_CONFIG_DONT_SHOW_TESTNET_WARNING=true

# "`-D` Don't assign a password"
RUN addgroup --gid 1000 -S electrum && \
    adduser --uid 1000 -D -S electrum -G electrum

COPY --from=base "Electrum-${ELECTRUM_VERSION}.tar.gz" /home/electrum

RUN apk --no-cache add --virtual runtime-dependencies libsecp256k1 libsecp256k1-dev \
  && apk --no-cache add --virtual build-dependencies gcc musl-dev python3-dev libffi-dev libressl-dev cargo pkgconfig \
  && chown electrum:electrum "/home/electrum/Electrum-${ELECTRUM_VERSION}.tar.gz" \
  && ELECTRUM_ECC_DONT_COMPILE=1 pip3 install --no-cache-dir cryptography==50.0.2 "/home/electrum/Electrum-${ELECTRUM_VERSION}.tar.gz" \
  && rm -f "/home/electrum/Electrum-${ELECTRUM_VERSION}.tar.gz" \
  && apk del build-dependencies

RUN mkdir -p /home/electrum/.electrum/wallets/ \
    /home/electrum/.electrum/testnet/wallets/ \
    /home/electrum/.electrum/testnet4/wallets/ \
    /home/electrum/.electrum/regtest/wallets/ \
    /home/electrum/.electrum/simnet/wallets/ \
    /home/electrum/.electrum/signet/wallets/ \
  && chown -R electrum:electrum /home/electrum

# numeric, so that e.g. Kubernetes `runAsNonRoot` can verify it (uid of user "electrum")
USER 1000:1000
WORKDIR /home/electrum
EXPOSE 7000

COPY docker-entrypoint.sh /usr/local/bin/
ENTRYPOINT ["docker-entrypoint.sh"]
