#!/bin/sh
set -eu

SIBOOT_HOME="$HOME/.siboot"
COMPAT_DIR="$SIBOOT_HOME/compat"
SITE_RAW="https://raw.githubusercontent.com/Mr3242-Scripter/ish/master/tools/siboot/sitecustomize.py"
SITE_CDN="https://cdn.jsdelivr.net/gh/Mr3242-Scripter/ish@master/tools/siboot/sitecustomize.py"
UPSTREAM_INSTALL="https://raw.githubusercontent.com/FrizzleM/siboot/main/ashell/install.sh"

if ! command -v apk >/dev/null 2>&1; then
    echo "iSH APK is not enabled. Enable the APK package manager, then run siboot-install again." >&2
    exit 1
fi

need_packages=0
command -v curl >/dev/null 2>&1 || need_packages=1
command -v python3 >/dev/null 2>&1 || need_packages=1
if [ "$need_packages" -eq 0 ]; then
    python3 -c 'import cryptography, ssl, socket, sys; raise SystemExit(0 if sys.version_info >= (3, 13) and ssl.OPENSSL_VERSION_INFO >= (3, 0, 0) and hasattr(ssl.SSLContext, "set_psk_client_callback") else 1)' >/dev/null 2>&1 || need_packages=1
fi

if [ "$need_packages" -eq 1 ]; then
    echo "Installing Python, cryptography, curl, and certificate packages..."
    apk update
    apk add python3 py3-cryptography curl ca-certificates openssl
fi

python3 - <<'PY'
import ssl
import sys
import cryptography

if sys.version_info < (3, 13):
    raise SystemExit("siboot needs Python 3.13 or later for TLS-PSK support.")
if ssl.OPENSSL_VERSION_INFO < (3, 0, 0):
    raise SystemExit("siboot needs OpenSSL 3 or later.")
if not hasattr(ssl.SSLContext, "set_psk_client_callback"):
    raise SystemExit("This Python build has no TLS-PSK client callback; use Python 3.13+ built with PSK support.")
print("Python %s, OpenSSL %s, and cryptography are ready." % (sys.version.split()[0], ssl.OPENSSL_VERSION))
PY

mkdir -p "$COMPAT_DIR" "$HOME/bin" "$HOME/Documents"

fetch_file() {
    target="$1"
    shift
    for url in "$@"; do
        if curl -fsSL --connect-timeout 20 -o "$target" "$url"; then
            return 0
        fi
    done
    return 1
}

echo "Installing the iSH compatibility adapter..."
if ! fetch_file "$COMPAT_DIR/sitecustomize.py" "$SITE_RAW" "$SITE_CDN"; then
    echo "Could not download the iSH compatibility adapter." >&2
    exit 1
fi

echo "Installing the upstream siboot package..."
if ! fetch_file "$SIBOOT_HOME/upstream-install.sh" "$UPSTREAM_INSTALL"; then
    echo "Could not download the upstream siboot installer." >&2
    exit 1
fi

# Upstream's installer checks for a-Shell by TERM_PROGRAM. Override that
# check only for this one installation subprocess; runtime remains TERM_PROGRAM=iSH.
TERM_PROGRAM=a-Shell SIBOOT_HOME="$SIBOOT_HOME" SIBOOT_NO_START=1 sh "$SIBOOT_HOME/upstream-install.sh"

if [ ! -x "$HOME/bin/siboot" ]; then
    echo "The upstream installer did not create $HOME/bin/siboot." >&2
    exit 1
fi

CURRENT="$(cat "$SIBOOT_HOME/app/current")"
CURRENT_ZIP="$SIBOOT_HOME/app/$CURRENT"
if [ ! -f "$CURRENT_ZIP" ]; then
    echo "The installed siboot package is missing: $CURRENT_ZIP" >&2
    exit 1
fi

echo "Checking the iSH adapter against the installed package..."
TERM_PROGRAM=iSH SIBOOT_HOME="$SIBOOT_HOME" PYTHONPATH="$COMPAT_DIR:$CURRENT_ZIP" \
    python3 -c 'from siboot import ashell; assert ashell.is_ashell(); assert ashell.app_name() == "iSH"; print("iSH adapter loaded.")'

echo "siboot is installed for iSH."
echo "Run: siboot"
