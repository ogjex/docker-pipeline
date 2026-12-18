# syntax=docker/dockerfile:1
# Build image: docker CLI + buildx, node (needed by actions), git, make, just, python3.
# Alpine is fine here: nothing in it needs glibc.
FROM node:20-alpine
RUN apk add --no-cache bash git curl jq make just python3 ca-certificates docker-cli docker-cli-buildx \
 && git config --system --add safe.directory '*'
