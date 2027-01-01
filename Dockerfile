# Builds Nenapu for hosts that run containers, such as Railway.
# At home you do not need this: see docs/install.md.
#
#   docker build -t nenapu .
#   docker run -p 8090:8090 -v nenapu:/data nenapu
#
# Everything Nenapu stores is in /data. Put a disk there, or the photos
# are gone with the container.

# Keep in step with the workflows in .github/workflows.
ARG FLUTTER=3.50.4

# The web gallery, which is compiled into the server.
FROM debian:stable-slim AS web
ARG FLUTTER
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch "$FLUTTER" https://github.com/flutter/flutter.git /opt/flutter \
    && git config --global --add safe.directory /opt/flutter
ENV PATH="/opt/flutter/bin:$PATH"
RUN flutter precache --web
WORKDIR /src/app
COPY app/ ./
# A release says so with NENAPU_VERSION. Railway gives the commit.
ARG NENAPU_VERSION
ARG RAILWAY_GIT_COMMIT_SHA
# --no-web-resources-cdn bundles the rendering engine, as scripts/build.sh does.
RUN version="${NENAPU_VERSION:-$(printf %.7s "$RAILWAY_GIT_COMMIT_SHA")}" \
    && flutter pub get \
    && flutter build web --release --no-web-resources-cdn \
       --dart-define="NENAPU_VERSION=${version:-development}"

# The server.
FROM golang:1.27 AS server
WORKDIR /src/server
COPY server/go.mod server/go.sum ./
RUN go mod download
COPY server/ ./
COPY --from=web /src/app/build/web/ internal/web/dist/
# A server must never ship with the placeholder page.
RUN test -f internal/web/dist/main.dart.js
ARG NENAPU_VERSION
ARG RAILWAY_GIT_COMMIT_SHA
RUN version="${NENAPU_VERSION:-$(printf %.7s "$RAILWAY_GIT_COMMIT_SHA")}" \
    && CGO_ENABLED=0 go build -trimpath \
       -ldflags "-s -w -X nenapu/server/internal/version.Version=${version:-development}" \
       -o /out/nenapu .

FROM alpine:3
COPY --from=server /out/nenapu /usr/local/bin/nenapu
# The host says where to listen with PORT. Railway does.
ENV PORT=8090
EXPOSE 8090
CMD ["sh", "-c", "exec nenapu serve --http \"0.0.0.0:$PORT\" --dir /data"]
