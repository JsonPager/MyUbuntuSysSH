#!/usr/bin/env bash
set +x
set -euo pipefail

if (( EUID != 0 || $# > 1 )); then
    printf '用法：sudo bash %s [源 config.json 路径]\n' "$0" >&2
    exit 1
fi

config_dir=/opt/dockerservice/xray_conf
config_file=$config_dir/config.json
source_file=${1:-}

if [[ -f $config_file && -s $config_file ]]; then
    printf '已保留现有配置 %s\n' "$config_file"
    exit 0
fi
if [[ -e $config_file || -L $config_file ]]; then
    printf '目标配置为空或不是普通文件，请检查 %s\n' "$config_file" >&2
    exit 1
fi
umask 077
mkdir -p -m 0755 -- "$config_dir"
temp_file=$(mktemp -- "$config_dir/.config.json.XXXXXXXX")
trap 'rm -f -- "$temp_file"' EXIT

if [[ -n $source_file ]]; then
    if [[ ! -f $source_file || ! -s $source_file || ! -r $source_file ]]; then
        printf '找不到可读取的源配置 %s\n' "$source_file" >&2
        exit 1
    fi
    cat -- "$source_file" > "$temp_file"
else
    if ! command -v openssl >/dev/null 2>&1; then
        printf '生成 Xray 配置需要 openssl。\n' >&2
        exit 1
    fi
    # OpenSSL 的 X25519 PKCS#8 DER 末尾是 32 字节原始私钥。
    private_key=$(openssl genpkey -algorithm X25519 -outform DER |
        tail -c 32 | openssl base64 -A | tr '/+' '_-' | tr -d '=')
    read -r client_id < /proc/sys/kernel/random/uuid
    short_id=$(openssl rand -hex 8)
    cat > "$temp_file" <<EOF
{
  "inbounds": [
    {
      "port": 9999,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "$client_id", "flow": "xtls-rprx-vision"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "dest": "www.example.com:443",
          "serverNames": ["www.example.com"],
          "privateKey": "$private_key",
          "shortIds": ["$short_id"]
        }
      }
    }
  ],
  "outbounds": [{"protocol": "freedom"}]
}
EOF
fi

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
