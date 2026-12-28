# orchescala-base-image
The base image for the worker apps of [orchescala](https://github.com/pme123/orchescala): Java 21 on Red Hat UBI 9, for `linux/amd64`.

It brings what an orchescala worker app needs on OpenShift: a health check on `/docs`, a heap limit that fits the container, trusted company certificates, and security patches.

## Use it in orchescala
You set it once, in your company project (`<company>-orchescala`). All generated projects get it from there.

1. The image, in `project/ProjectDef.scala`:
   ```scala
   val dockerBaseImage = "ghcr.io/pme123/orchescala-base-image:1.0.0"
   ```
2. The entrypoint, in the `SbtConfig` of `CompanyDevConfig.scala`. It adds the certificates, then starts the worker app:
   ```scala
   private lazy val companySbtConfig = SbtConfig(
     // ...
     dockerRepository = BuildInfo.dockerRepository,
     dockerBaseImage = BuildInfo.dockerBaseImage,
     dockerSettings = Seq(
       """dockerEntrypoint := "/opt/sbin/entrypoint.sh" +: dockerEntrypoint.value"""
     )
   )
   ```
   Without this step the app starts too, but trusts only public certificates.
3. Publish the company project, then run `./helper.scala update` in each project.

For a new version of the image, change the line in `ProjectDef.scala`. The default port of orchescala (`workerAppPort`, 5555) is the default of the health check; if your `WorkerConfig` sets another one, set `WORKER_APP_PORT` to the same value.

## Settings
| Variable | Default | |
|---|---|---|
| `WORKER_APP_PORT` | `5555` | port of the health check (`GET /docs`) |
| `EXTRA_CA_CERTS` | | certificates Java trusts in addition: a file (PEM or DER), a directory (with its sub directories) or a `tar` / `tar.gz` archive |
| `STS_TRUSTSTORE` | | the same, for deployments that already set it - both together are possible |
| `STS_SERVICE_KEYSTORE`, `STS_SERVICE_KEYSTORE_PASSWORD` | | file with the key store of the app (client certificate), and file with its password |
| `STS_MAX_RAM_PERCENTAGE` | | heap limit in percent, wins over the one in `JDK_JAVA_OPTIONS` |
| `JDK_JAVA_OPTIONS` | `-XX:MaxRAMPercentage=70` | options for `java`; if you set it, repeat the heap limit |
| `TZ` | `Europe/Zurich` | time zone |

- The service CA of OpenShift is trusted automatically.
- The certificates of eMudhra are not trusted (CVE-2026-91403). If you need one, add it with `EXTRA_CA_CERTS`.
- With extra certificates, the entrypoint sets `javax.net.ssl.trustStore` to a copy in the temp directory, so `/tmp` must be writable.
- The image runs as user 185, or as a random user id on OpenShift. After `USER root` in your own image, switch back to `USER 185`.

## Versions
The image has its own version, independent of orchescala: the newest entry in the [changelog](CHANGELOG.md). A released version is never overwritten.

- **CI** (pull request, `main`): build, smoke test and scan.
- **Release** (by hand): the same, then pushes the image and the tag. For the very first release choose `first_release`, then make the package public in its settings on GitHub.
- **Patch** (on request, with `release` chosen, otherwise a dry run): scans the released image. If a CRITICAL or HIGH finding has a fix, it releases the next patch version with the newest Red Hat updates. Red means it needs a hand, mostly a newer Red Hat image.

The released images are assessed every night. A patch is only released if a finding concerns the worker apps.

### Verify an image
From 1.0.1 on, the workflows sign the image ([artifact attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations)). This proves that this repository built it:
```bash
gh attestation verify oci://ghcr.io/pme123/orchescala-base-image:1.0.1 --repo pme123/orchescala-base-image
```
A tag can be moved, a digest cannot. So use `<version>@sha256:<digest>`, where the image has to be exactly the verified one.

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
