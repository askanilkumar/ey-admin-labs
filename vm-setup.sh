#!/bin/bash
# EY GenAI lab - runs INSIDE each VM (Ubuntu 24.04). Called by setup-vms.sh - do not run by hand.
# Installs: XFCE desktop in the browser (KasmVNC + Caddy HTTPS), Chrome, VS Code, and course Python at /opt/lab (on PATH automatically - no venv to activate).
# __FQDN__ and __PASSWORD__ are filled in by setup-vms.sh
exec 3>&1 4>&2                        # keep console for the final RESULT line
exec > /var/log/lab-setup.log 2>&1      # full log inside the VM
set -x
export DEBIAN_FRONTEND=noninteractive
FQDN="__FQDN__"
PASS="__PASSWORD__"
U=azureuser
H=/home/$U
APT="apt-get -o DPkg::Lock::Timeout=900"     # waits if Ubuntu auto-update is running
CODENAME=$(. /etc/os-release; echo $VERSION_CODENAME)
COURSE=$H/labs/EY_GENAI_DEC26          # lab files are pushed here by the trainer
mkdir -p $COURSE /var/lib/lab-setup
rm -f $H/labs/SETUP_DONE $H/labs/SETUP_FAILED /var/lib/lab-setup/SETUP_*   # status files live in /var/lib/lab-setup

# --- 1. Packages ---
$APT update
$APT install -y xfce4 xfce4-terminal dbus-x11 ssl-cert python3-venv python3-pip \
  git curl wget jq gnupg debian-keyring debian-archive-keyring apt-transport-https
$APT remove -y light-locker xfce4-screensaver || true

# --- 2. Caddy (HTTPS web server, official repo) ---
curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/gpg.key | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt > /etc/apt/sources.list.d/caddy-stable.list
$APT update
$APT install -y caddy

# --- 3. User + common password ---
id $U >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo $U
echo "$U:$PASS" | chpasswd
usermod -aG ssl-cert $U

# --- 4. Swap file (safety net) ---
if [ ! -f /swapfile ]; then fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile && echo "/swapfile none swap sw 0 0" >> /etc/fstab; fi

# --- 5. KasmVNC (desktop in the browser) ---
URL=$(curl -s https://api.github.com/repos/kasmtech/KasmVNC/releases/latest | jq -r '.assets[].browser_download_url' | grep "${CODENAME}.*amd64.deb" | head -1)
[ -z "$URL" ] && URL="https://github.com/kasmtech/KasmVNC/releases/download/v1.3.4/kasmvncserver_${CODENAME}_1.3.4_amd64.deb"
wget -q -O /tmp/kasmvnc.deb "$URL"
$APT install -y /tmp/kasmvnc.deb

mkdir -p $H/.vnc
cat > $H/.vnc/kasmvnc.yaml <<EOF
network:
  interface: 127.0.0.1
  websocket_port: 8444
  ssl:
    require_ssl: false
desktop:
  resolution:
    width: 1600
    height: 900
EOF
cat > $H/.vnc/xstartup <<'EOF'
#!/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
export PATH=/opt/lab/bin:$PATH
exec startxfce4
EOF
chmod +x $H/.vnc/xstartup
touch $H/.vnc/.de-was-selected
chown -R $U:$U $H/.vnc
# Browser login: user azureuser + common password
su - $U -c "printf '%s\n%s\n' '$PASS' '$PASS' | kasmvncpasswd -u $U -wo" || \
su - $U -c "printf '%s\n%s\n' '$PASS' '$PASS' | vncpasswd -u $U -wo"

cat > /etc/systemd/system/kasmvnc.service <<EOF
[Unit]
Description=KasmVNC desktop
After=network.target

[Service]
Type=forking
User=$U
ExecStartPre=-/usr/bin/vncserver -kill :1
ExecStart=/usr/bin/vncserver :1
ExecStop=/usr/bin/vncserver -kill :1
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable kasmvnc
systemctl restart kasmvnc

# --- 6. HTTPS on 443 (free Let's Encrypt cert for the VM's DNS name) ---
printf '%s {\n  reverse_proxy 127.0.0.1:8444\n}\n' "$FQDN" > /etc/caddy/Caddyfile
systemctl enable caddy
systemctl restart caddy

# --- 7. Chrome + VS Code ---
wget -q -O /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
$APT install -y /tmp/chrome.deb
wget -q -O /tmp/code.deb "https://code.visualstudio.com/sha/download?build=stable&os=linux-deb-x64"
$APT install -y /tmp/code.deb
mkdir -p $H/.vscode
echo '{ "password-store": "basic" }' > $H/.vscode/argv.json
chown -R $U:$U $H/.vscode
su - $U -c "code --install-extension ms-python.python --install-extension ms-toolsai.jupyter" || true

mkdir -p $H/Desktop
rm -f $H/Desktop/code.desktop $H/Desktop/xfce4-terminal.desktop        # replaced by the Labs icons below
cp /usr/share/applications/google-chrome.desktop $H/Desktop/ 2>/dev/null
cat > $H/Desktop/vscode-labs.desktop <<EOF
[Desktop Entry]
Type=Application
Name=VS Code (Labs)
Exec=/usr/bin/code $COURSE
Icon=vscode
Terminal=false
EOF
cat > $H/Desktop/terminal-labs.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Terminal (Labs)
Exec=xfce4-terminal --working-directory=$COURSE
Icon=utilities-terminal
Terminal=false
EOF
chmod +x $H/Desktop/*.desktop
chown -R $U:$U $H/Desktop
# Mark icons as trusted so XFCE does not ask "Launch anyway?" on first click
for f in $H/Desktop/*.desktop; do
  SUM=$(sha256sum "$f" | cut -d' ' -f1)
  su - $U -c "dbus-launch gio set '$f' metadata::xfce-exe-checksum $SUM" 2>/dev/null || true
done

# --- 8. Python for the course: one shared setup at /opt/lab, used automatically ---
#     Participants just type python / pip install / streamlit run - nothing to activate.
rm -rf $H/labs/.venv                                   # remove any old per-user venv
[ -x /opt/lab/bin/python ] || python3 -m venv /opt/lab
/opt/lab/bin/pip install -q --upgrade pip
/opt/lab/bin/pip install -q openai langchain langchain-openai langgraph chromadb qdrant-client python-dotenv ipykernel streamlit
/opt/lab/bin/python -m ipykernel install --name lab --display-name "Python 3 (Lab)"
chown -R $U:$U /opt/lab                                # participants can pip install without sudo
# /opt/lab/bin first in PATH for every terminal (login and non-login)
echo 'export PATH=/opt/lab/bin:$PATH' > /etc/profile.d/lab-python.sh
grep -q '/opt/lab/bin' /etc/bash.bashrc || echo 'export PATH=/opt/lab/bin:$PATH' >> /etc/bash.bashrc
# VS Code: use the lab Python by default, never auto-activate anything
mkdir -p $H/.config/Code/User
cat > $H/.config/Code/User/settings.json <<'EOF'
{
  "python.defaultInterpreterPath": "/opt/lab/bin/python",
  "python.terminal.activateEnvironment": false,
  "workbench.startupEditor": "none"
}
EOF
cat > $H/labs/.env <<'EOF'
AZURE_OPENAI_ENDPOINT=https://<your-resource>.openai.azure.com/
AZURE_OPENAI_API_KEY=<key>
AZURE_OPENAI_API_VERSION=<api-version>
CHAT_DEPLOYMENT=<chat-deployment-name>
EMBED_DEPLOYMENT=<embedding-deployment-name>
EOF
chown -R $U:$U $H

# --- 9. Self-check: report clearly what works ---
set +x
exec 1>&3 2>&4
FAIL=""
systemctl is-active --quiet kasmvnc || FAIL="$FAIL kasmvnc"
systemctl is-active --quiet caddy   || FAIL="$FAIL caddy"
command -v code          >/dev/null || FAIL="$FAIL vscode"
command -v google-chrome >/dev/null || FAIL="$FAIL chrome"
/opt/lab/bin/python -c "import openai, langchain_openai, langgraph, chromadb, qdrant_client, streamlit" 2>/dev/null || FAIL="$FAIL python-libs"
grep -q '/opt/lab/bin' /etc/bash.bashrc && grep -q '/opt/lab/bin' $H/.vnc/xstartup || FAIL="$FAIL python-path"
if [ -z "$FAIL" ]; then
  touch /var/lib/lab-setup/SETUP_DONE;   echo "RESULT: OK - https://$FQDN"
else
  echo "$FAIL" > /var/lib/lab-setup/SETUP_FAILED; echo "RESULT: FAILED -$FAIL"
fi
