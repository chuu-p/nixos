#!/usr/bin/env bash
# One control-login test using all four credentials from the rendered sops secret.
PID=$(systemctl show home-assistant -p MainPID --value)
PP=$(sudo sh -c "tr '\0' '\n' < /proc/$PID/environ" | grep '^PYTHONPATH=' | cut -d= -f2-)
PY=$(sudo readlink /proc/$PID/exe)
IP=${1:-192.168.178.123}

sudo env PYTHONPATH="$PP" "$PY" - "$IP" <<'PYEOF'
import sys
import pytapo

ip = sys.argv[1]
vals = {}
for line in open("/run/secrets/tapo-cloud"):
    line = line.strip()
    if "=" in line and not line.startswith("#"):
        k, v = line.split("=", 1)
        vals[k] = v
cam_user = vals.get("TAPO_CAM_USERNAME", "apollo")
cam_pw = vals.get("TAPO_CAM_PASSWORD", "")
cloud_email = vals.get("TAPO_CLOUD_EMAIL", "")
cloud_pw = vals.get("TAPO_CLOUD_PASSWORD", "")
print(f"control test on {ip}: cam={cam_user}(pw len {len(cam_pw)}), cloud pw len {len(cloud_pw)}")
for label, user, pw, cloudpw in [
    ("camera account (apollo)", cam_user, cam_pw, ""),
    ("tp-link pw as admin", "admin", cloud_pw, cloud_pw),
]:
    try:
        c = pytapo.Tapo(ip, user, pw, cloudPassword=cloudpw)
        info = c.getBasicInfo()
        print(f"  {label} -> CONTROL WORKS")
    except Exception as e:
        cause = getattr(e, "__cause__", None)
        print(f"  {label} -> fail: {e}" + (f" (code: {cause})" if cause else ""))
PYEOF
