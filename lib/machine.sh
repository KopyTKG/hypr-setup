# lib/machine.sh — what this machine already has, for bootstrap.sh and install.sh.

has_battery() {   # a laptop battery; a mouse or headset reports scope Device
  local d
  for d in /sys/class/power_supply/*; do
    [[ -r $d/type && $(<"$d/type") == Battery ]] || continue
    [[ -r $d/scope && $(<"$d/scope") == Device ]] || return 0
  done
  return 1
}

# On, or set up for it: the last byte of the EFI variable is 1 when it is on. A value that
# cannot be read counts as on, and so do sbctl's keys: then nothing touches the boot files.
secure_boot() {
  local v byte dir=${EFIVARS:-/sys/firmware/efi/efivars}
  [[ -d ${SBCTL_KEYS:-/var/lib/sbctl/keys} || -d /usr/share/secureboot/keys ]] && return 0
  for v in "$dir"/SecureBoot-*; do
    [[ -e $v ]] || continue
    byte=$(od -An -tu1 "$v" 2>/dev/null | awk 'NF { b = $NF } END { print b }')
    [[ $byte == 0 ]] || return 0
  done
  return 1
}

uses_sbctl() { secure_boot && command -v sbctl >/dev/null 2>&1; }

unsigned_boot_files() {   # the files sbctl reports as not signed, one a line
  sudo sbctl verify 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E '✗|not signed' | sort -u || true
}

# resign_boot <unsigned before>: sign again what sbctl already keeps signed (its own list,
# nothing is added to it), then say so if a file is unsigned that was not before. Some may
# always be: a boot loader can check kernels its own way.
resign_boot() {
  local new ok=1
  sudo sbctl sign-all || ok=0
  new=$(comm -13 <(printf '%s\n' "$1") <(unsigned_boot_files))
  if [[ -n $new ]]; then
    red "  ! NOT signed any more, do not reboot before this is fixed:"
    red "$new"
  elif (( ! ok )); then
    red "  ! sbctl sign-all failed: check 'sudo sbctl verify' before you reboot"
  else
    green "  → boot files signed again (sbctl), nothing newly unsigned"
  fi
}

other_login_manager() {   # prints it when one other than SDDM is enabled (plasmalogin, gdm, ...)
  local dm
  dm=$(basename "$(readlink /etc/systemd/system/display-manager.service 2>/dev/null)" .service)
  [[ -n $dm && $dm != sddm ]] && printf '%s\n' "$dm"
}

uses_networkmanager() { systemctl is-enabled --quiet NetworkManager.service 2>/dev/null; }
