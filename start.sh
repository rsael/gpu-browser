#!/bin/bash
# Virtual screen + Chrome, streamed by Selkies (and noVNC as a fallback) behind a login on :3000.
T0=$(date +%s); S=/status; mkdir -p $S $XDG_DATA_HOME $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
log(){ echo "[$(( $(date +%s)-T0 ))s] $*" | tee -a $S/boot.txt; }
: "${PASSWORD:?set PASSWORD}"; USER_NAME=${CUSTOM_USER:-gamer}; RES=${RESOLUTION:-1920x1080}
START_URL=${START_URL:-https://webgpureport.org/}
GPU_FLAGS=${GPU_FLAGS:---ignore-gpu-blocklist --use-angle=vulkan --enable-features=Vulkan --disable-vulkan-surface --enable-unsafe-webgpu}
log "boot"
Xvfb :0 -screen 0 8192x4096x24 -s 0 -dpms +extension COMPOSITE +extension DAMAGE +extension GLX +extension RANDR \
  +extension RENDER +extension MIT-SHM +extension XFIXES +extension XTEST +iglx +render -nolisten tcp -ac -noreset >/tmp/xvfb.log 2>&1 &
for i in $(seq 50); do [ -e /tmp/.X11-unix/X0 ] && break; sleep 0.1; done
selkies resize "$RES" >/dev/null 2>&1; log "screen up"
openbox >/dev/null 2>&1 &
# Selkies: WebSocket streaming on localhost:8081, the login is Caddy's.
LD_PRELOAD=/opt/gb/libnvgpufilter.so NVGPUFILTER_DEBUG=1 selkies --port=8081 --enable-https=false --enable-basic-auth=false --encoder=h264enc --framerate=60 \
  --enable-resize=true >$S/selkies.log 2>&1 &
( while true; do
    google-chrome $GPU_FLAGS --no-sandbox --test-type --no-first-run --no-default-browser-check --disable-dev-shm-usage \
      --password-store=basic --user-data-dir=/root/chrome --start-maximized \
      --remote-debugging-port=9222 --remote-allow-origins=* $EXTRA_FLAGS "$START_URL" >/tmp/chrome.log 2>&1
    sleep 1; START_URL=about:blank
  done ) &
x11vnc -display :0 -localhost -rfbport 5900 -nopw -forever -shared -quiet -noxdamage >/dev/null 2>&1 &
websockify --web /usr/share/novnc 127.0.0.1:6080 127.0.0.1:5900 >/dev/null 2>&1 &
python3 /opt/gb/control.py >$S/control.log 2>&1 &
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
		@link query k=$PASSWORD
		handle @link {
			header Set-Cookie "gbk=$PASSWORD; Path=/; Max-Age=86400; Secure; HttpOnly; SameSite=Lax"
			redir * / 302
		}
		@nocookie {
			not header_regexp Cookie gbk=$PASSWORD
		}
		basicauth @nocookie {
			$USER_NAME $HASH
		}
		redir /novnc /novnc/vnc.html?autoconnect=true&resize=scale&reconnect=true&path=novnc/websockify 302
		handle /control* {
			reverse_proxy 127.0.0.1:8090
		}
		handle_path /novnc/* {
			reverse_proxy 127.0.0.1:6080 {
				transport http {
					keepalive off
				}
			}
		}
		handle_path /status/* {
			root * /status
			file_server
		}
		handle {
			reverse_proxy 127.0.0.1:8081 {
				transport http {
					keepalive off
				}
			}
		}
	}
}
CF
caddy run --config /tmp/Caddyfile --adapter caddyfile >/tmp/caddy.log 2>&1 &
for i in $(seq 100); do wget -qO- http://127.0.0.1:3000/healthz >/dev/null 2>&1 && break; sleep 0.1; done; log "web front up"
for i in $(seq 100); do wget -qO- http://127.0.0.1:8081/ >/dev/null 2>&1 && break; sleep 0.2; done; log "selkies up"
{ nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>&1; sleep 3; python3 /opt/gb/gpu_report.py 2>&1; } > $S/gpu.txt.tmp; mv $S/gpu.txt.tmp $S/gpu.txt
log "gpu report written"
wait
