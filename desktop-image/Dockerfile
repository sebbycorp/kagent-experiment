# Desktop tools image for kagent standalone sandboxes.
#
# kagent replaces ENTRYPOINT/CMD with its own guest binary, so this image only
# supplies programs. Nothing here starts on its own: run
# /usr/local/bin/start-desktop.sh inside the sandbox to bring the desktop up.
#
# The sandbox has no outbound network by default, so everything is installed now.
FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        # X server with no display hardware, and the VNC server that exports it
        xvfb x11vnc \
        # WebSocket-to-TCP bridge. The noVNC client is in the kagent UI, not here:
        # Debian's novnc package would add Node.js and 90 MB nothing uses.
        websockify \
        # Window manager. hsetroot is the wallpaper setter fluxbox looks for;
        # without one it opens an error dialog at start.
        fluxbox hsetroot x11-utils xauth fonts-dejavu-core \
        # The three things on the desktop: terminal, browser, file manager
        xterm chromium pcmanfm \
        # certutil, so the browser can be told to trust kagent's egress gateway
        libnss3-tools \
        # Panel with one-click launchers for them, and the icons it shows
        tint2 adwaita-icon-theme \
        # For an agent driving the desktop: screenshots, synthetic input, clipboard
        scrot xdotool xclip \
        # Bridges the X clipboard to VNC's, so copy in the desktop reaches the
        # browser. x11vnc alone only carries the browser-to-desktop direction.
        autocutsel \
        # Command-line tools for work inside the sandbox. The sandbox usually has
        # no package mirror to install from later, so they are baked in.
        #   editors and viewers
        vim nano less \
        #   fetching and GitHub: gh is the GitHub CLI
        curl wget git gh openssh-client ca-certificates \
        #   data and files
        jq ripgrep tree file zip unzip \
        #   languages and build basics
        python3 python3-pip python3-venv make \
        #   shell and process tools
        bash bash-completion procps htop iproute2 \
    && rm -rf /var/lib/apt/lists/*

# Same UID as the kagent guest image, which is what the durable /data volume
# is known to work with. /data itself is mounted over at runtime.
RUN groupadd --gid 65532 nonroot \
    && useradd --uid 65532 --gid 65532 --create-home --home-dir /home/nonroot --shell /bin/bash nonroot \
    && mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix

COPY start-desktop.sh /usr/local/bin/start-desktop.sh
COPY config/tint2rc config/tint2rc-launchers /etc/xdg/tint2/
COPY config/fluxbox-init /home/nonroot/.fluxbox/init
COPY config/fluxbox-menu /home/nonroot/.fluxbox/menu
COPY config/fluxbox-overlay /home/nonroot/.fluxbox/overlay
COPY config/applications/ /usr/share/applications/
COPY config/chromium-policies.json /etc/chromium/policies/managed/lab.json
COPY bin/ /usr/local/bin/
RUN chmod 0755 /usr/local/bin/start-desktop.sh /usr/local/bin/lab-* /usr/local/bin/desktop-* /usr/local/bin/xdotool \
    && chown -R 65532:65532 /home/nonroot

ENV HOME=/home/nonroot \
    DISPLAY=:1 \
    LANG=C.UTF-8
USER 65532:65532
WORKDIR /home/nonroot

LABEL org.opencontainers.image.description="Xvfb + x11vnc + websockify desktop tools image for kagent sandboxes (lab)."
