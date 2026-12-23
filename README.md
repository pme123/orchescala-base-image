# orchescala-base-image
Base image for [orchescala](https://github.com/pme123/orchescala) worker apps: Java 21 on Red Hat UBI 9 (`linux/amd64`).

```scala
dockerBaseImage  := "ghcr.io/pme123/orchescala-base-image:1.0.0",
dockerEntrypoint := Seq("/opt/sbin/entrypoint.sh", s"${(Docker / defaultLinuxInstallLocation).value}/bin/my-worker")
```

## Settings
| Variable | Default | |
|---|---|---|
| `WORKER_APP_PORT` | `5555` | port of the health check (`GET /docs`) |
| `EXTRA_CA_CERTS` | | PEM file, or directory with PEM files, that Java trusts in addition |
| `JDK_JAVA_OPTIONS` | `-XX:MaxRAMPercentage=70` | options for `java`; if you set it, repeat the heap limit |
| `TZ` | `Europe/Zurich` | time zone |

- The service CA of OpenShift is trusted automatically.
- With extra certificates, the entrypoint sets `javax.net.ssl.trustStore` to a copy in the temp directory, so `/tmp` must be writable.
- The image runs as user 185, or as a random user id on OpenShift. After `USER root` in your own image, switch back to `USER 185`.

## Versions
The image has its own version, independent of orchescala: the newest entry in the [changelog](CHANGELOG.md). A released version is never overwritten.

- **CI** (pull request, `main`): build, smoke test and scan.
- **Release** (by hand): the same, then pushes the image and the tag. For the very first release choose `first_release`, then make the package public in its settings on GitHub.
- **Nightly Patch**: scans the released image. If a CRITICAL or HIGH finding has a fix, it releases the next patch version with the newest Red Hat updates. Red means it needs a hand, mostly a newer Red Hat image.

GitHub stops the schedule of a public repository after 60 days without activity: start it again under *Actions*.

## Build
Needs Docker with buildx and [Trivy](https://trivy.dev).
```bash
./build.sh build && ./build.sh test && ./build.sh scan
```

## Update the Red Hat image
Take the newest tag of the [catalog](https://catalog.redhat.com/software/containers/ubi9/openjdk-21-runtime) and its digest for the `FROM`, and add a version to the changelog:
```bash
docker buildx imagetools inspect registry.access.redhat.com/ubi9/openjdk-21-runtime:latest
```
