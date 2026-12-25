#!/usr/bin/env bash
# Install optional per-machine system packages, /etc files, and systemd units.
set -euo pipefail
(( EUID != 0 )) || { echo 'Run as your regular user; sudo is used only for system changes.' >&2; exit 1; }
(( $# <= 1 )) || { echo 'Usage: scripts/install-system.sh [profile]' >&2; exit 1; }

profile=${1:-default}
[[ "$profile" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo 'Invalid machine profile.' >&2; exit 1; }

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
sysdir="$repo/system/$profile"
[[ -d "$sysdir" ]] || exit 0

if [[ -f "$sysdir/packages-arch.txt" ]] && command -v pacman >/dev/null; then
    mapfile -t packages < "$sysdir/packages-arch.txt"
    if (( ${#packages[@]} )); then
        for package in "${packages[@]}"; do
            [[ "$package" =~ ^[a-z0-9][a-z0-9@._+-]*$ ]] || { echo "Invalid package name: $package" >&2; exit 1; }
        done
        if ! pacman -Q -- "${packages[@]}" >/dev/null 2>&1; then
            sudo pacman -S --needed -- "${packages[@]}"
        fi
    fi
fi

udev_changed=0
systemd_changed=0
tlp_changed=0

if [[ -d "$sysdir/etc" ]]; then
    while IFS= read -r -d '' src; do
        rel=${src#"$sysdir/etc/"}
        dst="/etc/$rel"
        if ! cmp -s -- "$src" "$dst" 2>/dev/null; then
            sudo install -Dm644 -- "$src" "$dst"
            case "$rel" in
                udev/rules.d/*) udev_changed=1 ;;
                systemd/system/*) systemd_changed=1 ;;
                tlp.d/*|tlp.conf) tlp_changed=1 ;;
            esac
        fi
    done < <(find "$sysdir/etc" -type f -print0 | sort -z)
fi

if (( systemd_changed )); then
    sudo systemctl daemon-reload
fi

if (( udev_changed )); then
    sudo udevadm control --reload-rules
    sudo udevadm trigger --subsystem-match=pci --subsystem-match=power_supply
fi

if [[ -f "$sysdir/services.txt" ]]; then
    mapfile -t services < "$sysdir/services.txt"
    to_enable=()
    for service in "${services[@]}"; do
        [[ "$service" =~ ^[A-Za-z0-9@._-]+$ ]] || { echo "Invalid service name: $service" >&2; exit 1; }
        if ! systemctl is-enabled --quiet -- "$service" 2>/dev/null; then
            to_enable+=("$service")
        fi
    done
    if (( ${#to_enable[@]} )); then
        sudo systemctl enable -- "${to_enable[@]}"
    fi
    for service in "${services[@]}"; do
        case "$service" in
            tlp.service)
                if (( tlp_changed )) || ! systemctl is-active --quiet tlp.service; then
                    sudo systemctl restart tlp.service
                fi
                ;;
            thermald.service)
                if ! systemctl is-active --quiet thermald.service; then
                    sudo systemctl start thermald.service
                fi
                ;;
        esac
    done
fi
