#!/bin/bash
# Starts the virtual screen, Chrome, the VNC stream and a password-protected web front on :3000.
T0=$(date +%s); S=/status; mkdir -p $S $XDG_DATA_HOME; log(){ echo "[$(( $(date +%s)-T0 ))s] $*" | tee -a $S/boot.txt; }
: "${PASSWORD:?set PASSWORD}"; USER_NAME=${CUSTOM_USER:-gamer}; RES=${RESOLUTION:-1920x1080}
START_URL=${START_URL:-https://webgpureport.org/}
GPU_FLAGS=${GPU_FLAGS:---ignore-gpu-blocklist --use-angle=vulkan --enable-features=Vulkan --disable-vulkan-surface --enable-unsafe-webgpu}
log "boot"
Xvfb :0 -screen 0 ${RES}x24 -nolisten tcp -ac >/dev/null 2>&1 &
for i in $(seq 50); do [ -e /tmp/.X11-unix/X0 ] && break; sleep 0.1; done; log "screen up"
openbox >/dev/null 2>&1 &
( while true; do
    google-chrome $GPU_FLAGS --no-sandbox --test-type --no-first-run --no-default-browser-check --disable-dev-shm-usage \
      --password-store=basic --user-data-dir=/root/chrome --start-maximized --window-position=0,0 --window-size=${RES/x/,} \
      --remote-debugging-port=9222 --remote-allow-origins=* $EXTRA_FLAGS "$START_URL" >/tmp/chrome.log 2>&1
    sleep 1; START_URL=about:blank
  done ) &
x11vnc -display :0 -localhost -rfbport 5900 -nopw -forever -shared -quiet -noxdamage >/dev/null 2>&1 &
websockify --web /usr/share/novnc 127.0.0.1:6080 127.0.0.1:5900 >/dev/null 2>&1 &
for i in $(seq 150); do xdotool search --class chrome >/dev/null 2>&1 && break; sleep 0.1; done; log "chrome window up"
HASH=$(caddy hash-password --plaintext "$PASSWORD")
cat > /tmp/Caddyfile <<CF
{
	admin off
	auto_https off
}
:3000 {
	route {
		respond /healthz "ok" 200
		basicauth {
			$USER_NAME $HASH
		}
		redir / /vnc.html?autoconnect=true&resize=scale&reconnect=true 302
		handle_path /status/* {
			root * /status
			file_server
		}
		reverse_proxy 127.0.0.1:6080
	}
}
CF
caddy run --config /tmp/Caddyfile --adapter caddyfile >/tmp/caddy.log 2>&1 &
for i in $(seq 50); do wget -qO- http://127.0.0.1:3000/healthz >/dev/null 2>&1 && break; sleep 0.1; done; log "web front up (ready)"
{ nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>&1; sleep 3; python3 /opt/gb/gpu_report.py 2>&1; } > $S/gpu.txt.tmp; mv $S/gpu.txt.tmp $S/gpu.txt
scrot -o $S/screen.png 2>/dev/null; log "gpu report written"
wait
