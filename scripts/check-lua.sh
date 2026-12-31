#!/usr/bin/env bash
# Fails when the interface script uses a name that does not exist, such as a function that was removed by accident.
set -euo pipefail
cd "$(dirname "$0")/../desktop/assets"
bad=$(luajit -bl yume.lua | grep -oE 'G(GET|SET) .*"[A-Za-z_]+"' | awk '{print $NF}' | tr -d '"' | sort -u | grep -vxE 'io|ipairs|math|os|pairs|require|table|tostring|tonumber|string|type|pcall|error|print|mp|unpack|next|select' || true)
[ -z "$bad" ] || { echo "Unknown names in yume.lua: $bad"; exit 1; }
