---
type: Rulebook
title: Docker best practices
description: "Dockerfiles and images for coding agents: Docker's own build guidance on base images, multi-stage builds, caching, secrets, non-root users, build checks and Compose."
sources:
  - id: docker-best-practices
    resource: https://docs.docker.com/build/building/best-practices/
    title: Building best practices
  - id: docker-multi-stage
    resource: https://docs.docker.com/build/building/multi-stage/
    title: Multi-stage builds
  - id: docker-cache
    resource: https://docs.docker.com/build/cache/optimize/
    title: Optimize cache usage in builds
  - id: docker-context
    resource: https://docs.docker.com/build/concepts/context/
    title: Build context
  - id: docker-secrets
    resource: https://docs.docker.com/build/building/secrets/
    title: Build secrets
  - id: docker-variables
    resource: https://docs.docker.com/build/building/variables/
    title: Build variables
  - id: dockerfile-ref
    resource: https://docs.docker.com/reference/dockerfile/
    title: Dockerfile reference
  - id: docker-build-checks
    resource: https://docs.docker.com/reference/build-checks/
    title: Build checks
  - id: docker-attestations
    resource: https://docs.docker.com/build/metadata/attestations/
    title: Build attestations
  - id: docker-engine-security
    resource: https://docs.docker.com/engine/security/
    title: Docker Engine security
  - id: docker-postinstall
    resource: https://docs.docker.com/engine/install/linux-postinstall/
    title: Linux post-installation steps for Docker Engine
  - id: docker-rootless
    resource: https://docs.docker.com/engine/security/rootless/
    title: Rootless mode
  - id: compose-secrets
    resource: https://docs.docker.com/compose/how-tos/use-secrets/
    title: Manage secrets securely in Docker Compose
  - id: aws-lambda-python-image
    resource: https://docs.aws.amazon.com/lambda/latest/dg/python-image.html
    title: Deploy Python Lambda Event Functions with container images
  - id: compose-production
    resource: https://docs.docker.com/compose/how-tos/production/
    title: Use Compose in production
stale_after: 2027-12-11T00:00:00Z
---
# Docker Best Practices — Agent Reference

> Token-efficient rulebook for LLM coding agents writing or reviewing Dockerfiles, `.dockerignore` files, image builds and Compose files built with BuildKit. Distilled from Docker's own documentation, chiefly *Building best practices*[^docker-best-practices] and the reference pages each section cites. Each section is self-contained; load only the sections the task needs. Rules are imperative; ✅ = do, 🔴 = don't.

## How to use this doc
- Find the relevant section ID(s) in the Index below and read only those. Sections cross-link by ID (e.g. "see §4").
- When a rule conflicts with an existing Dockerfile, follow the rule unless the user says otherwise, and flag the conflict.
- **A rule tagged "Dockerfile 1.x" needs that Dockerfile syntax version** — which `# syntax=docker/dockerfile:1` (§1) provides. A rule tagged with an Engine or BuildKit version needs that version where the build or container runs.
- **Examples assume a Debian or Ubuntu base** (`apt-get`, `groupadd`/`useradd`, `bash`). On Alpine use `apk`, `addgroup -S`/`adduser -S` and `sh`; a distroless image has no shell or package manager at all, so every `RUN` belongs in an earlier stage.
- What runs *inside* the image (Python style, a Lambda's handler) lives in that domain's rulebook — route through `best-practices/INDEX.md`. Infrastructure that runs the container (Terraform) has its own rulebook too.

## Index
- **§1 Dockerfile basics** — the `syntax` directive, build checks, instruction casing.
- **§2 Base images** — trusted and minimal; pin by digest; rebuild often.
- **§3 Multi-stage builds** — separate build from runtime; named stages; targets.
- **§4 Build context & `.dockerignore`** — send the builder only what it needs.
- **§5 Layers & cache** — order for the cache; `apt-get` in one `RUN`; bind and cache mounts.
- **§6 Secrets** — never in `ARG` or `ENV`; secret and SSH mounts.
- **§7 Instructions** — `RUN`, `COPY` vs `ADD`, `ENV` vs `ARG`, `WORKDIR`, `LABEL`, `EXPOSE`, `VOLUME`, `ONBUILD`.
- **§8 Process, signals & health** — exec form, PID 1, `ENTRYPOINT` + `CMD`, `HEALTHCHECK`.
- **§9 Users & runtime security** — non-root `USER`; capabilities; the `docker` group; rootless mode.
- **§10 Container design** — ephemeral, one concern per container, no extra packages.
- **§11 CI, provenance & SBOM** — build and test in CI; attestations; external cache.
- **§12 Compose** — production overrides, restart policy, no code bind mounts.

---

## §1 Dockerfile basics
- ✅ Start every Dockerfile with `# syntax=docker/dockerfile:1`. BuildKit then pulls the latest stable Dockerfile syntax before the build; without it, BuildKit uses its bundled frontend.[^dockerfile-ref] Parser directives must be the first lines of the file.[^dockerfile-ref]
- ✅ Run build checks: `docker build --check .` evaluates the Dockerfile without producing output.[^docker-build-checks] Which checks exist depends on the Dockerfile syntax version.[^dockerfile-ref]
- ✅ To make check failures fail the build, add `# check=error=true` (Dockerfile 1.8+) — and then **pin the syntax to a specific version**, or a check added in a later release can break the build unannounced.[^dockerfile-ref]
- ✅ Skip a check only by name, with a reason in a comment: `# check=skip=JSONArgsRecommended`. Names are case-sensitive PascalCase.[^dockerfile-ref]
- ✅ Use one consistent casing for instructions, lowercase stage names, and unique stage names (checks `ConsistentInstructionCasing`, `StageNameCasing`, `DuplicateStageName`).[^docker-build-checks]
- 🔴 `MAINTAINER` is deprecated — record the author with a `LABEL`.[^docker-build-checks]

## §2 Base images
- ✅ Choose a base image from a trusted source — Docker Official Images, Verified Publisher, or Docker-Sponsored Open Source — and the **smallest** one that meets the requirements: fewer packages, fewer vulnerabilities, faster pulls.[^docker-best-practices]
- ✅ Consider separate bases for build and for runtime: production rarely needs compilers, build systems or debugging tools (§3).[^docker-best-practices]
- ✅ **Tags are mutable.** For a reproducible build with an audit trail, pin the base by digest: `FROM alpine:3.21@sha256:<digest>`.[^docker-best-practices]
- ✅ A digest pin opts out of automatic security fixes, so pair it with an updater that opens pull requests — e.g. Dependabot with `package-ecosystem: "docker"` — rather than leaving it to rot.[^docker-best-practices]
- ✅ Rebuild images regularly. `docker build --pull` fetches a newer base for a moving tag; `--no-cache` re-runs every layer (fresh packages) but does **not** refresh the base — combine them when both are wanted.[^docker-best-practices]

## §3 Multi-stage builds
- ✅ Use multi-stage builds: build in one stage, `COPY --from` only the artifacts into a minimal final stage, and leave toolchains behind. Prefer one Dockerfile over a Dockerfile plus a separate build script.[^docker-multi-stage]
- ✅ **Name stages** (`FROM golang:1.26 AS build`) and copy by name (`COPY --from=build /bin/hello /bin/hello`), so reordering stages does not break the copy.[^docker-multi-stage]
- ✅ Use `--target <stage>` to build a `debug` or `test` stage alongside the lean production one. BuildKit builds only the stages the target depends on.[^docker-multi-stage]
- ✅ When several images share most of their setup, put it in a common base stage that the others build `FROM`; it builds once.[^docker-best-practices]
- ✅ `COPY --from` also takes an external image (`COPY --from=nginx:latest /etc/nginx/nginx.conf /nginx.conf`) — pin it as you would a base (§2).[^docker-multi-stage]

## §4 Build context & `.dockerignore`
- ✅ Every project with a Dockerfile has a `.dockerignore` at the context root, excluding what the build does not need — dependency directories such as `node_modules`, build output, logs and temp files.[^docker-context][^docker-cache] Exclude local secrets (`.env` files, credentials) too, so a broad `COPY . .` cannot bake them into a layer.
- ✅ A Dockerfile other than the default can have its own `<name>.dockerignore` beside it (e.g. `build.Dockerfile.dockerignore`); it takes precedence over the root file.[^docker-context]
- ✅ Know the syntax: Go `filepath.Match` patterns plus `**`; `!` re-includes; **the last matching line wins**.[^docker-context]
- 🔴 Don't `COPY` a path `.dockerignore` excludes — it is not in the context (check `CopyIgnoredFile`).[^docker-context][^docker-build-checks]

## §5 Layers & cache
- ✅ **Order for the cache:** expensive, rarely changing steps first; frequently changing steps last. Copy the dependency manifests (`package.json` and the lockfile), install, *then* `COPY . .` the source.[^docker-cache]
- ✅ **`apt-get update` and `apt-get install` in the same `RUN`**, every time. A separate `RUN apt-get update` is cached and later installs use stale package lists.[^docker-best-practices]

  ```dockerfile
  RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
   && rm -rf /var/lib/apt/lists/*
  ```

- ✅ Sort multi-line package lists alphanumerically, one per line — fewer duplicates, easier review.[^docker-best-practices] Remove `/var/lib/apt/lists/*` in the same `RUN`. Official Debian and Ubuntu images already run `apt-get clean`.[^docker-best-practices] That `rm` pattern and an apt cache mount (next bullets) are **alternatives** — 🔴 don't combine them; deleting the lists inside the mount empties the cache.
- ✅ Pin a package version (`package-foo=1.3.*`) when an unexpected upgrade would break the build.[^docker-best-practices]
- ✅ Use a **cache mount** for package-manager caches so rebuilds download only what changed: `RUN --mount=type=cache,target=/root/.npm npm install` (Dockerfile 1.2+ for `RUN --mount`). The target is the cache directory of the user running the step — `/root/...` assumes root. A cache mount is created owned by root (uid and gid 0), so a step running as another user also needs `uid=`/`gid=` on the mount; placing installs before `USER` (§9) avoids that.[^docker-cache][^dockerfile-ref]
- ✅ For apt, mount both `/var/cache/apt` and `/var/lib/apt` with `sharing=locked` (apt needs exclusive access), and first remove `/etc/apt/apt.conf.d/docker-clean` and set `Keep-Downloaded-Packages "true"`, as the Dockerfile reference's apt example does.[^dockerfile-ref][^docker-cache] Without those two lines the image's own apt config discards the downloaded packages and the mount caches little.
- ✅ Use a **bind mount** for files a `RUN` needs only transiently, instead of `COPY`ing them into a layer: `RUN --mount=type=bind,source=requirements.txt,target=/tmp/requirements.txt pip install --requirement /tmp/requirements.txt`. Bind-mounted files never persist in the image.[^docker-best-practices][^docker-cache]
- ✅ Use here-documents (`RUN <<EOF` … `EOF`) for multi-command steps rather than long `&&` chains.[^docker-best-practices]

## §6 Secrets
- 🔴 **Never pass a secret through `ARG` or `ENV`.** Build arguments persist in image metadata, `docker history` and provenance attestations; `ENV` persists into every container (check `SecretsUsedInArgOrEnv`).[^docker-variables][^dockerfile-ref][^docker-build-checks]
- 🔴 Don't set a secret and `unset` it in a later instruction — the earlier layer still holds it and can be dumped.[^docker-best-practices]
- ✅ **Secret mounts:** pass with `docker build --secret id=aws,src=$HOME/.aws/credentials .` and consume with `RUN --mount=type=secret,id=aws …`. The secret is available only for that one instruction, at `/run/secrets/<id>` unless `target=` says otherwise; `env=` exposes it as a variable instead (Dockerfile 1.10+).[^docker-secrets][^dockerfile-ref]
- ✅ **SSH mounts** for private Git: `docker buildx build --ssh default .`, consumed by `ADD git@github.com:…`[^docker-secrets] or `RUN --mount=type=ssh …`.[^dockerfile-ref]
- ✅ For a remote Git build context, authenticate with the predefined `GIT_AUTH_TOKEN` or `GIT_AUTH_HEADER` secrets.[^docker-secrets]

## §7 Instructions
- ✅ **`COPY`** for anything that ends up in the image and for copying between stages. **`ADD`** only to fetch a remote artifact — with `ADD --checksum=sha256:…` (Dockerfile 1.6+) — or a Git URL. `ADD` also auto-extracts local tar archives, so 🔴 don't use it for a plain copy.[^docker-best-practices][^dockerfile-ref]
- ✅ **`ARG`** parameterises the build and is not persisted into containers; **`ENV`** persists into every container. For a value only the build needs, use `ARG` or a single-command prefix (`RUN DEBIAN_FRONTEND=noninteractive apt-get …`), not `ENV`.[^docker-variables][^dockerfile-ref]
- ✅ A global `ARG` (before the first `FROM`) is not visible inside a stage until redeclared there with a bare `ARG NAME`.[^docker-variables]
- ✅ Use `ENV` for `PATH` extensions and version numbers that several instructions share (`ENV PG_VERSION=9.3.4`).[^docker-best-practices]
- ✅ **Pipes:** `/bin/sh -c` reports only the last command's exit status. Prefix `set -o pipefail &&` so a failed `curl | tar` fails the build — and where the default shell lacks `pipefail` (`dash`), choose one that has it: `RUN ["/bin/bash", "-c", "set -o pipefail && …"]`.[^docker-best-practices]
- ✅ **`WORKDIR`** with absolute paths. 🔴 Not `RUN cd … && …` chains.[^docker-best-practices]
- ✅ **`LABEL`** for organisation, licensing and automation metadata; quote values containing spaces.[^docker-best-practices]
- ✅ **`EXPOSE`** the port the service conventionally listens on. 🔴 No host IP or host-port mapping in `EXPOSE` (check `ExposeInvalidFormat`).[^docker-best-practices][^docker-build-checks]
- ✅ **`VOLUME`** for database storage, configuration storage, and any mutable or user-serviceable data the container creates.[^docker-best-practices]
- ✅ **`ONBUILD`** images get their own tag (e.g. `-onbuild`), and an `ONBUILD COPY` fails any child build whose context lacks the file — use it sparingly.[^docker-best-practices]

## §8 Process, signals & health
- ✅ **Exec form** for `CMD` and `ENTRYPOINT`: `CMD ["executable", "param"]` — double quotes, it is JSON (check `JSONArgsRecommended`).[^dockerfile-ref][^docker-build-checks]
- 🔴 No shell-form `ENTRYPOINT`: it runs under `/bin/sh -c`, so the process is not PID 1, never receives `SIGTERM` from `docker stop`, and is killed with `SIGKILL` after the timeout.[^dockerfile-ref]
- ✅ `ENTRYPOINT` sets the image's main command; `CMD` supplies its default arguments (`ENTRYPOINT ["s3cmd"]` + `CMD ["--help"]`). When they combine, both use exec form.[^docker-best-practices][^dockerfile-ref]
- ✅ An entrypoint script ends with `exec "$@"`, so the real process replaces the shell, becomes PID 1, and receives signals.[^docker-best-practices][^dockerfile-ref]
- ✅ Setting `ENTRYPOINT` resets a `CMD` inherited from the base image — set `CMD` again.[^dockerfile-ref]
- ✅ **`HEALTHCHECK`** for a long-running service: `HEALTHCHECK --interval=30s --timeout=3s CMD curl -f http://localhost/ || exit 1`. Exit 0 is healthy, 1 unhealthy; 🔴 never exit 2 (reserved).[^dockerfile-ref] The command must exist in the **final** image — a slim or distroless image may have neither `curl` nor a shell, so use the exec form and a binary the image ships (or the application's own health subcommand). Use `--start-period` for slow starters; `--start-interval` needs Engine 25.0+.[^dockerfile-ref]
- ✅ Only the last `CMD`, `ENTRYPOINT` and `HEALTHCHECK` in a Dockerfile take effect — one of each.[^dockerfile-ref]

## §9 Users & runtime security
- ✅ **Run as a non-root user** whenever the service allows: create the user and group with an explicit UID/GID, then switch to it with `USER`. Explicit IDs keep them stable across rebuilds.[^docker-best-practices]
- ✅ **Where it goes:** create the user in the **final** stage (a user made in a build stage does not exist in the next `FROM`), and put `USER` after every step that needs root — package installs included — just before `ENTRYPOINT`/`CMD`. Leave the code root-owned so the process cannot rewrite it; give the user ownership only of the paths it writes (`RUN mkdir /app/data && chown app:app /app/data`), and a home directory (`useradd -m`, or set `HOME`) if its tools write caches there.

  ```dockerfile
  FROM python:3.12-slim@sha256:<digest>
  RUN groupadd -r -g 10001 app && useradd --no-log-init -r -m -u 10001 -g app app
  WORKDIR /app
  COPY . .
  RUN mkdir /app/data && chown app:app /app/data
  USER app
  CMD ["python", "-m", "app"]
  ```

- ✅ A **distroless** final stage cannot run `useradd`: copy the user's `/etc/passwd` and `/etc/group` entries from a build stage, or switch to a non-root user the base image documents.
- ✅ Pass `--no-log-init` to `useradd` (a large UID can otherwise exhaust disk). Give the user a primary group — without one the process runs with the `root` group.[^docker-best-practices][^dockerfile-ref]
- 🔴 No `sudo` in images (unpredictable TTY and signal forwarding); if something must start as root and drop privileges, use a tool such as `gosu`. Don't toggle `USER` back and forth.[^docker-best-practices]
- ✅ Drop every Linux capability the container does not explicitly need; add capabilities only with a stated reason.[^docker-engine-security]
- 🔴 **The `docker` group grants root-level privileges** on the host, and only trusted users should control the daemon.[^docker-postinstall][^docker-engine-security] Never add an account to the group casually, and treat a container given the Docker socket as root on the host.
- ✅ Where the host allows, prefer **rootless mode**, which runs the daemon and containers as an unprivileged user inside a user namespace; or enable user-namespace remapping (Docker 1.10+), which is off by default.[^docker-rootless][^docker-engine-security]
- 🔴 Never expose the Docker API over plain HTTP; protect it with TLS or reach it over SSH (`DOCKER_HOST=ssh://user@host`).[^docker-engine-security]

## §10 Container design
- ✅ **Ephemeral containers:** a container can be stopped, destroyed, rebuilt and replaced with minimal setup. Keep state in volumes or external services.[^docker-best-practices]
- ✅ **One concern per container** (web app, database and cache in three containers), connected over Docker networks. One process per container is a rule of thumb — an init process or a server that forks workers is fine.[^docker-best-practices]
- 🔴 Don't install packages "in case they are useful" (an editor in a database image). Every package adds size, build time and attack surface.[^docker-best-practices]

## §11 CI, provenance & SBOM
- ✅ Build, tag and test the image in CI on every pull request.[^docker-best-practices]
- ✅ **AWS Lambda images are the exception to the attestation defaults below:** AWS requires `--provenance=false` for an image Lambda will run — so no `--sbom` either — and recommends an explicit `--platform linux/amd64` (or `linux/arm64`) matching the function's architecture. Lambda also runs the container as its own least-privileged user, so §9's `USER` is not needed there.[^aws-lambda-python-image]
- ✅ Everywhere else: BuildKit (v0.11+) attaches a minimal **provenance** attestation by default. Opt in to an **SBOM** with `--sbom=true` and to full provenance with `--provenance=mode=max` when the image ships to others.[^docker-attestations][^docker-variables]
- 🔴 `--provenance=mode=max` records build arguments — one more reason no secret goes in an `ARG` (§6).[^dockerfile-ref]
- ✅ Attestations need a builder that supports them: the `docker` driver only with the containerd image store; `docker-container`, `kubernetes` and `remote` drivers always.[^docker-attestations]
- ✅ CI builders are ephemeral — share the cache through an external backend: `--cache-to` and `--cache-from` on `docker buildx build`, or in GitHub Actions the `cache-to` / `cache-from` inputs of `docker/build-push-action` (e.g. `type=registry,ref=<repo>:buildcache,mode=max`).[^docker-cache]

## §12 Compose
- ✅ Keep production differences in an override file (`compose.production.yaml`) that lists only what changes, applied with `docker compose -f compose.yaml -f compose.production.yaml up -d`.[^compose-production]
- ✅ In production: no bind mounts of application code (the code lives in the image), a restart policy such as `restart: always`, production log levels and service settings through the environment, and host ports chosen for the host.[^compose-production]
- ✅ Redeploy one service with `docker compose build web` then `docker compose up --no-deps -d web`, so its dependencies are not recreated.[^compose-production]
- ✅ **Runtime secrets** go in Compose `secrets:` — declared at the top level (e.g. `file: ./db_password.txt`) and granted per service — and are mounted at `/run/secrets/<name>`. 🔴 Not `environment:` values: environment variables leak into logs and debugging output.[^compose-secrets] (§6 covers *build* secrets.)
- ✅ Everything above about images applies to the images Compose builds and pulls — pin them (§2).

---

## Sources

[^docker-best-practices]: Building best practices
[^docker-multi-stage]: Multi-stage builds
[^docker-cache]: Optimize cache usage in builds
[^docker-context]: Build context
[^docker-secrets]: Build secrets
[^docker-variables]: Build variables
[^dockerfile-ref]: Dockerfile reference
[^docker-build-checks]: Build checks
[^docker-attestations]: Build attestations
[^docker-engine-security]: Docker Engine security
[^docker-postinstall]: Linux post-installation steps for Docker Engine
[^docker-rootless]: Rootless mode
[^compose-secrets]: Manage secrets securely in Docker Compose
[^aws-lambda-python-image]: Deploy Python Lambda Event Functions with container images
[^compose-production]: Use Compose in production
