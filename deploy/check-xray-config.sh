#!/usr/bin/env bash
set -eu

config=/usr/local/etc/xray/config.json
config_dir=${config%/*}
user=$(systemctl show --property=User --value xray.service)
user=${user:-root}
group=$(systemctl show --property=Group --value xray.service)
group=${group:-$(id -gn -- "$user")}
repaired=false

if [[ ${1:-} == setup ]]; then
  chown "root:$group" "$config_dir" "$config"
  chmod 0750 "$config_dir"
  chmod 0640 "$config"
elif ! runuser -u "$user" -g "$group" -- test -r "$config"; then
  # Repair the legacy installer settings. Leave other permission failures for diagnosis.
  dir_metadata=$(stat -c '%U:%G:%a' -- "$config_dir")
  file_metadata=$(stat -c '%U:%G:%a' -- "$config")
  if [[ ! -L "$config_dir" && ! -L "$config" && -d "$config_dir" && -f "$config" &&
        ( $dir_metadata == root:nogroup:750 || $dir_metadata == "root:$group:750" ) &&
        ( $file_metadata == root:nogroup:640 || $file_metadata == "root:$group:640" ) ]]; then
    chgrp -- "$group" "$config_dir" "$config"
    repaired=true
    printf 'Исправлена группа доступа к конфигурации Xray: %s\n' "$group"
  fi
fi

# Xray can include configuration values in parse errors.
if ! runuser -u "$user" -g "$group" -- /usr/local/bin/xray run -test -format json -config "$config" >/dev/null 2>&1; then
  printf 'Проверка конфигурации Xray от имени %s:%s завершилась ошибкой.\n' "$user" "$group" >&2
  exit 1
fi

if [[ "$repaired" == true ]] && systemctl is-failed --quiet xray.service; then
  systemctl start xray.service
fi
