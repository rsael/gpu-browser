# Throwaway GPU Chrome desktop for RunPod: Chrome on a virtual screen, streamed with Selkies (noVNC as fallback),
# behind a login, with a self-shutdown timer.
FROM debian:bookworm-slim AS shim
RUN apt-get update && apt-get install -y --no-install-recommends gcc libc6-dev
COPY nvgpufilter.c /src/
RUN gcc -O2 -shared -fPIC -Wall -o /src/libnvgpufilter.so /src/nvgpufilter.c -ldl

FROM debian:bookworm-slim
ARG SELKIES_VERSION=2.3.1
ENV DEBIAN_FRONTEND=noninteractive NVIDIA_VISIBLE_DEVICES=all NVIDIA_DRIVER_CAPABILITIES=all \
    DISPLAY=:0 XDG_DATA_HOME=/tmp/xdg XDG_CONFIG_HOME=/tmp/xdg HOME=/root \
    XDG_RUNTIME_DIR=/tmp/runtime PULSE_RUNTIME_PATH=/tmp/runtime/pulse PULSE_SERVER=unix:/tmp/runtime/pulse/native
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates wget xvfb x11vnc novnc websockify openbox caddy xdotool scrot python3 procps \
      libvulkan1 libegl1 libgles2 libgl1 libgbm1 libva2 fonts-liberation fonts-noto-color-emoji \
 && wget -q -O /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
 && wget -q -O /tmp/selkies.deb https://github.com/selkies-project/selkies/releases/download/${SELKIES_VERSION}/selkies-${SELKIES_VERSION}-amd64.deb \
 && apt-get install -y --no-install-recommends /tmp/chrome.deb /tmp/selkies.deb \
 && rm -rf /tmp/*.deb /var/lib/apt/lists/*
COPY start.sh gpu_report.py control.py /opt/gb/
COPY --from=shim /src/libnvgpufilter.so /opt/gb/
RUN chmod +x /opt/gb/start.sh
EXPOSE 3000
CMD ["/opt/gb/start.sh"]
