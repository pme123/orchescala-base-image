# Changelog
The newest entry is the version of the image. Versions follow [Semantic Versioning](https://semver.org).

## 1.0.1 (2026-12-24)
### Security
- The CA certificates of eMudhra are no longer trusted (CVE-2026-91403, Red Hat does not fix it).
- No programs with setuid or setgid rights.
- The image is signed: a build provenance proves that it comes from the workflow of this repository.

## 1.0.0 (2026-12-23)
### Added
- Red Hat UBI 9 with OpenJDK 21 (`ubi9/openjdk-21-runtime` 1.24-6), pinned by digest, with the newest updates.
- Entrypoint: trusts the service CA of OpenShift and the certificates of `EXTRA_CA_CERTS`.
- Heap limit: 70 % of the memory of the container.
- Health check on `/docs` (`WORKER_APP_PORT`, default 5555).

