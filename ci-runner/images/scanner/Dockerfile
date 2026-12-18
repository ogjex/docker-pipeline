# syntax=docker/dockerfile:1
# Scanner image: betterleaks, trivy, syft, sonar-scanner, just, make, python3.
# Debian (glibc) on purpose: the sonar-scanner bundle ships a glibc Java runtime.
ARG GO_TAG=bookworm
FROM golang:${GO_TAG} AS go-tools
ARG BETTERLEAKS_VERSION=latest
RUN GOBIN=/out go install github.com/betterleaks/betterleaks/v2@${BETTERLEAKS_VERSION}

FROM node:20-bookworm-slim
ARG TARGETARCH
ARG SONAR_SCANNER_VERSION=6.2.1.4610
ARG JUST_VERSION=
ARG TRIVY_VERSION=
ARG SYFT_VERSION=

RUN apt-get update \
 && apt-get install -y --no-install-recommends curl ca-certificates jq unzip git make python3 tree \
 && rm -rf /var/lib/apt/lists/* \
 && git config --system --add safe.directory '*'

COPY --from=go-tools /out/betterleaks /usr/local/bin/betterleaks

RUN set -eux; \
    curl -sSfL https://raw.githubusercontent.com/anchore/syft/main/install.sh \
      | sh -s -- -b /usr/local/bin ${SYFT_VERSION}; \
    curl -sSfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh \
      | sh -s -- -b /usr/local/bin ${TRIVY_VERSION}; \
    curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh \
      | bash -s -- --to /usr/local/bin ${JUST_VERSION:+--tag ${JUST_VERSION}}

RUN set -eux; \
    case "${TARGETARCH:-amd64}" in amd64) a=x64;; arm64) a=aarch64;; *) echo "unsupported arch: ${TARGETARCH}" >&2; exit 1;; esac; \
    curl -sSfL -o /tmp/sonar.zip \
      "https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-${SONAR_SCANNER_VERSION}-linux-${a}.zip"; \
    unzip -q /tmp/sonar.zip -d /opt; rm /tmp/sonar.zip; \
    ln -s "/opt/sonar-scanner-${SONAR_SCANNER_VERSION}-linux-${a}/bin/sonar-scanner" /usr/local/bin/sonar-scanner
