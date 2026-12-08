#!/usr/bin/env bash
#
# QEMU lifecycle helper for the EchoRadio Molecule scenario.
#
# The scenario is ansible-native: Molecule only runs playbooks. This script
# creates a disposable qcow2 overlay on a pinned cloud image, injects an SSH
# key through cloud-init, forwards the guest SSH port to localhost, and stops
# the process again. The image itself is cached outside the repository.
#
# Required:
#   VM_DIR             Molecule ephemeral directory
#   VM_IMAGE_URL       Cloud image URL
#   VM_IMAGE_SHA256    Checksum for that exact image
#
# Optional:
#   VM_NAME            Guest and process name (default: echoradio-test)
#   VM_IMAGE_CACHE     Image cache directory (default: ~/.cache/echoradio-molecule)
#   VM_SSH_PORT        Host SSH port (default: 2222)
#   VM_CPUS            vCPUs (default: 2)
#   VM_MEMORY          Memory in MiB (default: 2048)
#   VM_DISK            Overlay virtual size (default: 20G)
#   VM_FIRMWARE        bios or uefi (default: bios)
#   VM_ACCEL           auto, kvm, or tcg (default: auto)

set -euo pipefail

action="${1:-}"
: "${VM_DIR:?VM_DIR must point at the Molecule ephemeral directory}"

vm_name="${VM_NAME:-echoradio-test}"
image_url="${VM_IMAGE_URL:-}"
image_sha256="${VM_IMAGE_SHA256:-}"
image_cache="${VM_IMAGE_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/echoradio-molecule}"
ssh_port="${VM_SSH_PORT:-2222}"
cpus="${VM_CPUS:-2}"
memory="${VM_MEMORY:-2048}"
disk="${VM_DISK:-20G}"
firmware="${VM_FIRMWARE:-bios}"
accel="${VM_ACCEL:-auto}"

overlay="$VM_DIR/root.qcow2"
seed="$VM_DIR/seed.iso"
pidfile="$VM_DIR/qemu.pid"
log="$VM_DIR/qemu.log"
key="$VM_DIR/id_ed25519"
user_data="$VM_DIR/user-data"
meta_data="$VM_DIR/meta-data"
ovmf_vars="$VM_DIR/OVMF_VARS.fd"
ovmf_code=""
cpu_model=""

have() { command -v "$1" >/dev/null 2>&1; }
die() { echo "qemu-vm: $*" >&2; exit 1; }

image_path() {
    printf '%s/%s' "$image_cache" "$(basename "$image_url")"
}

verify_image() {
    local image="$1"
    printf '%s  %s\n' "$image_sha256" "$image" | sha256sum --check --status -
}

ensure_image() {
    [[ -n "$image_url" ]] || die "VM_IMAGE_URL is required"
    [[ -n "$image_sha256" ]] || die "VM_IMAGE_SHA256 is required"
    mkdir -p "$image_cache"

    local image
    image="$(image_path)"
    if [[ -f "$image" ]] && ! verify_image "$image"; then
        echo "Cached image does not match the pinned checksum; downloading again." >&2
        rm -f "$image"
    fi
    if [[ ! -f "$image" ]]; then
        echo "Downloading $image_url" >&2
        curl --fail --location --retry 3 --output "${image}.part" "$image_url"
        mv "${image}.part" "$image"
        verify_image "$image" || {
            rm -f "$image"
            die "checksum mismatch for $image"
        }
    fi
}

is_running() {
    [[ -s "$pidfile" ]] || return 1
    local pid
    pid="$(cat "$pidfile")"
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null
}

require_tools() {
    local missing=()
    local tool
    for tool in qemu-system-x86_64 qemu-img ssh-keygen sha256sum curl; do
        have "$tool" || missing+=("$tool")
    done
    if (( ${#missing[@]} > 0 )); then
        die "missing required tools: ${missing[*]}"
    fi
}

write_cloud_init() {
    local public_key
    public_key="$(cat "${key}.pub")"
    cat > "$user_data" <<EOF
#cloud-config
hostname: ${vm_name}
fqdn: ${vm_name}
manage_etc_hosts: true
ssh_pwauth: false
disable_root: true
package_update: false
ssh_authorized_keys:
  - ${public_key}
EOF
    cat > "$meta_data" <<EOF
instance-id: ${vm_name}
local-hostname: ${vm_name}
EOF
}

make_seed() {
    rm -f "$seed"
    if have cloud-localds; then
        cloud-localds "$seed" "$user_data" "$meta_data"
    elif have genisoimage; then
        genisoimage -quiet -output "$seed" -volid cidata -joliet -rock "$user_data" "$meta_data"
    elif have xorriso; then
        xorriso -as mkisofs -quiet -output "$seed" -volid cidata -joliet -rock "$user_data" "$meta_data"
    elif have mkisofs; then
        mkisofs -quiet -output "$seed" -volid cidata -joliet -rock "$user_data" "$meta_data"
    else
        die "no cloud-init seed tool; install cloud-image-utils or genisoimage"
    fi
}

resolve_accel() {
    if [[ "$accel" == "auto" ]]; then
        if [[ -r /dev/kvm && -w /dev/kvm ]]; then
            accel="kvm"
        else
            accel="tcg"
        fi
    fi
    case "$accel" in
        kvm) cpu_model="host" ;;
        tcg)
            cpu_model="max"
            echo "No usable /dev/kvm; falling back to TCG (slow)." >&2
            ;;
        *) die "VM_ACCEL must be auto, kvm, or tcg" ;;
    esac
}

resolve_firmware() {
    [[ "$firmware" == "uefi" ]] || return 0
    local code
    local candidates=(
        /usr/share/edk2/x64/OVMF_CODE.4m.fd
        /usr/share/edk2/x64/OVMF_CODE.fd
        /usr/share/OVMF/OVMF_CODE_4M.fd
        /usr/share/OVMF/OVMF_CODE.fd
        /usr/share/edk2-ovmf/x64/OVMF_CODE.fd
    )
    for code in "${candidates[@]}"; do
        if [[ -f "$code" ]]; then
            ovmf_code="$code"
            local vars="${code/CODE/VARS}"
            [[ -f "$vars" ]] || die "found $code but not $vars"
            cp "$vars" "$ovmf_vars"
            return 0
        fi
    done
    die "VM_FIRMWARE=uefi but no OVMF firmware found; install edk2-ovmf or use VM_FIRMWARE=bios"
}

create_vm() {
    require_tools
    if is_running; then
        echo "QEMU VM ${vm_name} is already running."
        return 0
    fi
    if have pgrep && pgrep -f "qemu-system-.*file=${overlay}" >/dev/null 2>&1; then
        die "a QEMU process is still using ${overlay}; run destroy first"
    fi

    mkdir -p "$VM_DIR"
    ensure_image

    # No process is using the files when the pidfile is absent or stale.
    rm -f "$overlay" "$seed" "$user_data" "$meta_data" "$ovmf_vars"
    qemu-img create -f qcow2 -F qcow2 -b "$(image_path)" "$overlay" "$disk" >/dev/null

    if [[ ! -f "$key" ]]; then
        ssh-keygen -q -t ed25519 -N "" -f "$key"
    fi
    write_cloud_init
    make_seed
    resolve_accel
    resolve_firmware

    if (exec 3<>"/dev/tcp/127.0.0.1/${ssh_port}") 2>/dev/null; then
        die "TCP port ${ssh_port} is already in use; set ECHORADIO_TEST_SSH_PORT"
    fi

    local args=(
        -name "$vm_name"
        -machine "q35,accel=${accel}"
        -cpu "$cpu_model"
        -smp "$cpus"
        -m "$memory"
        -drive "if=virtio,format=qcow2,file=${overlay}"
        -drive "if=virtio,format=raw,file=${seed}"
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${ssh_port}-:22"
        -device "virtio-net-pci,netdev=net0"
        -device "virtio-rng-pci"
        -display none
        -serial "file:${log}"
        -monitor none
        -pidfile "$pidfile"
        -daemonize
    )
    if [[ "$firmware" == "uefi" ]]; then
        args+=(
            -drive "if=pflash,format=raw,readonly=on,file=${ovmf_code}"
            -drive "if=pflash,format=raw,file=${ovmf_vars}"
        )
    fi

    qemu-system-x86_64 "${args[@]}"
    [[ -s "$pidfile" ]] || die "QEMU did not write a pidfile; see ${log}"
    echo "QEMU VM ${vm_name} started on 127.0.0.1:${ssh_port}."
    echo "Serial log: ${log}"
}

destroy_vm() {
    if [[ -s "$pidfile" ]]; then
        local pid
        pid="$(cat "$pidfile")"
        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
            local _
            for _ in $(seq 1 30); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 1
            done
            if kill -0 "$pid" 2>/dev/null; then
                kill -9 "$pid" 2>/dev/null || true
            fi
        fi
    fi

    # Recover from a lost pidfile without touching unrelated QEMU processes.
    if have pgrep; then
        local stale
        stale="$(pgrep -f "qemu-system-.*file=${overlay}" || true)"
        if [[ -n "$stale" ]]; then
            kill $stale 2>/dev/null || true
        fi
    fi

    rm -f "$pidfile" "$overlay" "$seed" "$user_data" "$meta_data" "$ovmf_vars" \
        "$log" "$key" "${key}.pub"
    echo "QEMU VM ${vm_name} destroyed."
}

case "$action" in
    create) create_vm ;;
    destroy) destroy_vm ;;
    *) die "usage: $0 create|destroy" ;;
esac
