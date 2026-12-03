# Desktop tools image for kagent standalone sandboxes.
#
# kagent replaces ENTRYPOINT/CMD with its own guest binary, so this image only
# supplies programs. Nothing here starts on its own: run
# /usr/local/bin/start-desktop.sh inside the sandbox to bring the desktop up.
#
# The sandbox has no outbound network by default, so everything is installed now.
FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e

ARG DEBIAN_FRONTEND=noninteractive
# Set to 1 for a browser inside the desktop (adds roughly 250 MB).
ARG WITH_FIREFOX=0

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        # X server with no display hardware, and the VNC server that exports it
        xvfb x11vnc \
        # WebSocket-to-TCP bridge, plus noVNC's static client for standalone use
        websockify novnc \
        # Window manager and a few things to look at. hsetroot is the wallpaper
        # setter fluxbox looks for; without one it opens an error dialog at start.
        fluxbox hsetroot xterm x11-apps x11-utils xauth fonts-dejavu-core \
        # General tools for work inside the sandbox
        python3 python3-tk bash ca-certificates curl git procps iproute2 \
    && if [ "$WITH_FIREFOX" = "1" ]; then apt-get install -y --no-install-recommends firefox-esr; fi \
    && rm -rf /var/lib/apt/lists/*

# Same UID as the kagent guest image, which is what the durable /data volume
# is known to work with. /data itself is mounted over at runtime.
RUN groupadd --gid 65532 nonroot \
    && useradd --uid 65532 --gid 65532 --create-home --home-dir /home/nonroot --shell /bin/bash nonroot \
    && mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix

COPY start-desktop.sh /usr/local/bin/start-desktop.sh
RUN chmod 0755 /usr/local/bin/start-desktop.sh

ENV HOME=/home/nonroot \
    DISPLAY=:1 \
    LANG=C.UTF-8
USER 65532:65532
WORKDIR /home/nonroot

LABEL org.opencontainers.image.description="Xvfb + x11vnc + websockify desktop tools image for kagent sandboxes (lab)."
