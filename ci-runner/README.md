# ci-runner

Docker images for CI jobs and a Forgejo Actions runner that uses them. Clone it, run `just bootstrap`,
and a machine (typically a laptop) can run your pipeline jobs, including offline once the images are built.

## What's in here

| Path | Purpose |
|---|---|
| `images/scanner/` | Scanner image: Betterleaks, Trivy, Syft, sonar-scanner, just, make, python3 (Debian slim) |
| `images/build/` | Build image: docker CLI + buildx, node, git, make, just, python3 (Alpine) |
| `images/<name>/VERSION` | Image version. The image is built as `ci-<name>:<VERSION>` |
| `versions.env` | Pinned tool versions, passed to every build as `--build-arg` |
| `tests/<name>.cmds` | Smoke tests: one command per line, run inside the image |
| `runner/` | Runner compose file, config template and `.env` example |
| `scripts/` | The logic behind the `just` recipes |
| `justfile` | The single entry point |

Each image becomes a runner **label** with the same name: `runs-on: scanner` runs a job in `ci-scanner:<VERSION>`.
Use the same label names on every machine so one workflow runs everywhere.

## Requirements

Docker (with Compose v2), [`just`](https://github.com/casey/just), `bash`, `git`. A Forgejo instance and a Docker network that it
is attached to (default name `forgejo`). Building the images needs internet once; running them does not.

## Setup

```bash
cp runner/env.example runner/.env
chmod 600 runner/.env
$EDITOR runner/.env          # FORGEJO_URL, RUNNER_UUID, RUNNER_TOKEN
just bootstrap               # build + smoke-test all images, render the runner config, start the runner
```

`RUNNER_UUID` and `RUNNER_TOKEN` come from Forgejo (runner v13 uses a UUID and token, not a registration token). If you already have a registered runner, use that UUID and token (you may have it written down in a secrets manager somewhere ;) ).
Afterwards, *Settings → Actions → Runners* shows the runner and its labels.

## Commands

```
just build [name|all]   build image(s)            PLATFORM=linux/arm64 just build
just test  [name|all]   smoke-test image(s)
just labels             print the runner labels
just config             render runner/config.yml from runner/config.tmpl.yml and runner/.env
just up | down | logs   manage the runner container
```

## Adding an image

1. `images/<name>/Dockerfile` and `images/<name>/VERSION`
2. `tests/<name>.cmds` with one command per tool
3. `just build <name> && just test <name> && just up`

The label `<name>:docker://ci-<name>:<VERSION>` is generated, and `just up` restarts the runner with it.
Bump `VERSION` whenever an image changes, so everyone can see which version a machine has.

The label `<name>:docker://ci-<name>:<VERSION>` is generated, and `just up` restarts the runner with it.
Bump `VERSION` whenever an image changes, so everyone can see which version a machine has.

## Notes

- **Architecture:** the Dockerfiles pick the right download for amd64 and arm64. Build on the machine that will run the image.
- **Versions:** empty values in `versions.env` mean "latest at build time". Pin them for reproducible builds.
- **Secrets:** never put tokens in an image. `runner/.env` and `runner/config.yml` hold the runner token and are git-ignored.
- **Security:** the runner mounts the host's Docker socket, which gives jobs control of the host's Docker. Run it only on
  machines and for repositories you trust.
- **Offline:** workflow actions such as `actions/checkout` are fetched from the actions host the first time. For fully offline use,
  mirror them into your local Forgejo.

## Status

The scripts were tested against a stub `docker` command. The Dockerfiles have **not** been built yet: run `just build`
and `just test` first and fix any download or path errors (Betterleaks module path, tool install scripts).

## License

Add a `LICENSE` file before publishing. The tools inside the images have their own licenses.
