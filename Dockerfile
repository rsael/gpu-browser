# Throwaway GPU Chrome desktop for RunPod: Chrome on a virtual screen, streamed with noVNC behind a password.
FROM debian:bookworm-slim
ENV DEBIAN_FRONTEND=noninteractive NVIDIA_VISIBLE_DEVICES=all NVIDIA_DRIVER_CAPABILITIES=all \
    DISPLAY=:0 XDG_DATA_HOME=/tmp/xdg XDG_CONFIG_HOME=/tmp/xdg HOME=/root
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates wget xvfb x11vnc novnc websockify openbox caddy xdotool scrot python3 procps \
      libvulkan1 libegl1 libgles2 libgl1 fonts-liberation fonts-noto-color-emoji \
 && wget -q -O /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
 && apt-get install -y --no-install-recommends /tmp/chrome.deb \
 && rm -rf /tmp/chrome.deb /var/lib/apt/lists/*
COPY start.sh gpu_report.py /opt/gb/
RUN chmod +x /opt/gb/start.sh
EXPOSE 3000
CMD ["/opt/gb/start.sh"]
