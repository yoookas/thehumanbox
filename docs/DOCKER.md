# Docker image

The image builds the web client and the native simulation server. The server
serves both the built client and the API on one port. The client is built with
`VITE_THB_API=same-origin`, so the browser uses the native server instead of a
browser-local WebAssembly world.

## Build and run

```sh
docker build -t thehumanbox .
docker run -d --name thehumanbox -p 8000:8000 -v thehumanbox-data:/data thehumanbox
```

Or pull the published image, tagged with the upstream release version:

```sh
docker pull ghcr.io/<owner>/<repo>:0.11.31   # linux/amd64 and linux/arm64
docker run -d --name thehumanbox -p 8000:8000 -v thehumanbox-data:/data \
  ghcr.io/<owner>/<repo>:0.11.31
```

The pushed tags are multi-architecture (`linux/amd64`, `linux/arm64`); Docker
picks the right one for the host. The architecture-specific tags
`<version>-amd64` and `<version>-arm64` are also published.

Each release also carries the image as one compressed tarball per
architecture, `thehumanbox-image-<version>-<arch>.tar.gz` (for example
`thehumanbox-image-0.11.31-amd64.tar.gz` and
`thehumanbox-image-0.11.31-arm64.tar.gz`) on the GitHub release for
`v<version>`. Load it without a registry:

```sh
gunzip -c thehumanbox-image-0.11.31-amd64.tar.gz | docker load
```

The tarball loads as `ghcr.io/<owner>/<repo>:<version>-<arch>`; the two
architectures keep separate names, so both can be loaded on one machine.

Open <http://localhost:8000>. The world is stored in the `/data` volume. There
is no web server in the image: put your own reverse proxy in front of port
8000, forwarding to the container and preserving the `Host` header. If the
proxy rewrites `Host`, add the public origin to `THB_EXTRA_CORS_ORIGINS`
instead; otherwise same-origin commands are refused.

The server runs with `THB_SANDBOX=1` by default, so the god tools and time
controls work. There is no login: anyone who can reach the port can command the
world. Keep the image on a private network, or put authentication in front of
it. `THB_SANDBOX=0` disables the mutating routes and leaves the world
read-only. Other useful variables: `THB_PROFILE` (default `local`, which turns
off the monthly world rollover), `THB_COMMAND_TOKEN`, and `MAX_POPULATION`.

The container speaks plain HTTP on port 8000. Terminate TLS in your reverse
proxy if the browser will connect over HTTPS.

## Persistent deployment

`compose.yaml` runs the image with a named volume and a restart policy:

```sh
docker compose pull
docker compose up -d
```

- `/data` is the only state. It holds `worlds/_live` (the hash of the active
  world), `worlds/<hash>/world.save` (the simulation checkpoint) and
  `worlds/<hash>/world.sqlite` (memories of dead organisms). Mount an empty
  directory and the next start creates a new world.
- The server checkpoints every 600 ticks (about 60 s at the default 100 ms
  tick) and writes a final save on SIGTERM. `docker stop`, `docker compose
  restart` and `docker compose up -d` after a pull therefore shut down cleanly;
  `stop_grace_period` is the time Docker allows for that. The compose restart
  policy starts the process again if it crashes. A hard kill (SIGKILL, power
  loss, OOM) can lose the ticks since the last checkpoint.
- A checkpoint is written to a temporary file, fsynced and renamed into place,
  so a crash never leaves a half-written `world.save`. `world.sqlite` is a
  SQLite database in WAL mode, though: do not copy it while the server is
  running if you need a consistent backup.
- Keep `THB_PROFILE=local` (the image default) for one long-lived world. Other
  profiles roll the world over and archive it.
- The app has no login. The compose file binds the port to loopback; keep
  authentication in the reverse proxy in front of it, or set `THB_SANDBOX=0`
  for a read-only world.

### Backup

`scripts/backup-world.sh` stops the container, lets the server write its final
save, archives `/data`, and starts it again:

```sh
scripts/backup-world.sh /srv/backups/thehumanbox
```

Keep a copy off the host. To restore, stop the service, put the archived
`worlds/` directory back at `/data/worlds` in the volume, and start it again.

### Upgrade

The compose file defaults to a version-pinned image. To upgrade: back up, edit
the tag (or set `THB_IMAGE`), then `docker compose pull && docker compose up -d`.
The container is recreated with the same volume and the world continues from
its last save. A release tarball works too: `docker load` it, then set
`THB_IMAGE` to the loaded `<version>-<arch>` tag.

### Health

`GET /health` returns 200 while the tick loop is alive and 503 when it has
stopped; the body reports tick age and memory pressure. Probe it through the
reverse proxy, or with `curl http://127.0.0.1:8000/health` on the host.

## GitHub workflows

- `upstream-sync.yml` runs daily (and on `workflow_dispatch`). It fetches
  `1homsi/thehumanbox@main`, merges it into a `sync/upstream-*` branch, runs
  `tsc`, `vitest` and `cargo check`, and opens a pull request. If the merge
  conflicts, it opens an issue listing the conflicting files and leaves the
  branch untouched. If a sync pull request is already open, it skips the run.
- `docker-image.yml` runs on pushes to `main` (and on `workflow_dispatch`). It
  builds one image per architecture on a native runner (`ubuntu-24.04` for
  amd64, `ubuntu-24.04-arm` for arm64), merges them into a multi-arch manifest
  list, and pushes `ghcr.io/<owner>/<repo>:latest` (plus the branch, commit
  and app version tags, e.g. `0.11.31`). On `main` it also saves each
  architecture as `thehumanbox-image-<version>-<arch>.tar.gz` and attaches
  them to the `v<version>` GitHub release, creating that release if it does not
  exist yet.

The repository must allow Actions to create pull requests:
**Settings → Actions → General → Workflow permissions → Allow GitHub Actions to
create and approve pull requests**.

The upstream repository's own workflows (`pipeline.yml`, `desktop-release.yml`,
and the scheduled world workflows) are written for the upstream repository and
need its Cloudflare and release secrets. Disable them in this repository's
Actions page and keep only the two workflows above; otherwise pushes and pull
requests will show failing upstream jobs.

The Docker build compiles the three WebAssembly modules, the native server and
the web client, so the first build is slow. Docker layer caching and the GHA
cache keep later builds faster.
