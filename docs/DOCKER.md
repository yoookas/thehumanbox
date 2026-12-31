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
docker pull ghcr.io/<owner>/<repo>:0.11.31
docker run -d --name thehumanbox -p 8000:8000 -v thehumanbox-data:/data \
  ghcr.io/<owner>/<repo>:0.11.31
```

Each release also carries the same image as a compressed tarball, named with
its architecture: `thehumanbox-image-<version>-<arch>.tar.gz` (for example
`thehumanbox-image-0.11.31-amd64.tar.gz`) on the GitHub release for
`v<version>`. Load it without a registry:

```sh
gunzip -c thehumanbox-image-0.11.31-amd64.tar.gz | docker load
```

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

## GitHub workflows

- `upstream-sync.yml` runs daily (and on `workflow_dispatch`). It fetches
  `1homsi/thehumanbox@main`, merges it into a `sync/upstream-*` branch, runs
  `tsc`, `vitest` and `cargo check`, and opens a pull request. If the merge
  conflicts, it opens an issue listing the conflicting files and leaves the
  branch untouched. If a sync pull request is already open, it skips the run.
- `docker-image.yml` runs on pushes to `main` (and on `workflow_dispatch`). It
  builds the image and pushes it to
  `ghcr.io/<owner>/<repo>:latest` (plus the branch, commit and app version
  tags, e.g. `0.11.31`). On `main` it also saves the image as
  `thehumanbox-image-<version>-<arch>.tar.gz` and attaches it to the
  `v<version>` GitHub release, creating that release if it does not exist yet.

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
