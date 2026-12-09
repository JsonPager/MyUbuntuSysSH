#!/usr/bin/env bash
set +x
set -euo pipefail

if (( EUID != 0 || $# > 1 )); then
    printf '用法：sudo bash %s [源 config.json 路径]\n' "$0" >&2
    exit 1
fi

config_dir=/opt/dockerservice/xray_conf
config_file=$config_dir/config.json
source_file=${1:-$(dirname -- "${BASH_SOURCE[0]}")/default/config.json}

if [[ -f $config_file && -s $config_file ]]; then
    printf '已保留现有配置 %s\n' "$config_file"
    exit 0
fi
if [[ -e $config_file || -L $config_file ]]; then
    printf '目标配置为空或不是普通文件，请检查 %s\n' "$config_file" >&2
    exit 1
fi
if [[ ! -f $source_file || ! -s $source_file || ! -r $source_file ]]; then
    printf '找不到可读取的源配置 %s\n' "$source_file" >&2
    exit 1
fi

umask 077
mkdir -p -m 0755 -- "$config_dir"
temp_file=$(mktemp -- "$config_dir/.config.json.XXXXXXXX")
trap 'rm -f -- "$temp_file"' EXIT
cat -- "$source_file" > "$temp_file"

# ghcr.io/xtls/xray-core:26.11.9 以 UID 65532 读取挂载目录中的配置。
chown 65532 -- "$temp_file"
# 同一目录下原子创建，避免并发执行时覆盖现有配置。
if ln -T -- "$temp_file" "$config_file"; then
    printf '已写入默认配置 %s\n' "$config_file"
elif [[ -f $config_file && -s $config_file ]]; then
    printf '已保留现有配置 %s\n' "$config_file"
else
    exit 1
fi
