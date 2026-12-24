# Red Hat UBI 9 with OpenJDK 21, pinned by tag and digest - see "Update the Red Hat image" in the README
FROM registry.access.redhat.com/ubi9/openjdk-21-runtime:1.24-6@sha256:1b6aaa0c6a87d0edf75abdb4f57f52d49b3cd2a82bc23578323bec3c51aac1fe

ARG VERSION=dev

LABEL name="orchescala-base-image" \
      version="${VERSION}" \
      release="1" \
      vendor="orchescala" \
      maintainer="orchescala" \
      summary="Base image for orchescala worker apps" \
      description="Java 21 on Red Hat UBI 9, with the entrypoint and the health check for orchescala worker apps" \
      io.k8s.display-name="orchescala-base-image" \
      io.k8s.description="Base image for orchescala worker apps" \
      url="https://github.com/pme123/orchescala-base-image" \
      org.opencontainers.image.title="orchescala-base-image" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.source="https://github.com/pme123/orchescala-base-image" \
      org.opencontainers.image.licenses="MIT"

# JDK_JAVA_OPTIONS is read by the `java` command; options on the command line of the app win over it
ENV TZ=Europe/Zurich \
    WORKER_APP_PORT=5555 \
    JDK_JAVA_OPTIONS="-XX:MaxRAMPercentage=70"

USER root
# the fixes Red Hat published after the image above, and gzip for a tar.gz with certificates
RUN microdnf update -y --nodocs --setopt=install_weak_deps=0 \
    && microdnf install -y --nodocs --setopt=install_weak_deps=0 gzip \
    && microdnf clean all
# - no program with the rights of its owner (setuid, setgid): the app does not need any
# - eMudhra is no longer trusted (CVE-2026-91403), Red Hat does not fix it
RUN find / -xdev -type f -perm /6000 -exec chmod a-s {} + \
    && for alias in $(keytool -list -cacerts -storepass changeit 2> /dev/null | sed -n 's/^\(emsign[^,]*\),.*/\1/p'); do \
         keytool -exportcert -rfc -cacerts -storepass changeit -alias "$alias" \
           -file "/etc/pki/ca-trust/source/blocklist/$alias.pem" || exit 1; \
       done \
    && update-ca-trust
COPY --chmod=755 entrypoint.sh /opt/sbin/entrypoint.sh
USER 185

ENTRYPOINT ["/opt/sbin/entrypoint.sh"]

# every orchescala worker app serves /docs without a login
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
    CMD curl -fsS -o /dev/null "http://localhost:${WORKER_APP_PORT}/docs" || exit 1
