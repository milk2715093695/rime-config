#!/bin/sh
# 把仓库内容与私有层合成为 Rime 用户目录。
# 用法: scripts/render.sh <私有层目录> <目标目录>
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
[ "$#" -eq 2 ] || { echo "用法: scripts/render.sh <私有层目录> <目标目录>"; exit 2; }

local_dir=$1
dest=$2
[ -d "$local_dir" ] || { echo "私有层目录不存在: $local_dir"; exit 1; }

mkdir -p "$dest"
dest_abs=$(cd "$dest" && pwd -P)
root_abs=$(cd "$ROOT" && pwd -P)
[ "$dest_abs" != "$root_abs" ] || { echo "目标目录不能是仓库本身"; exit 2; }

rsync -a --delete \
  --exclude '.git/' \
  --exclude '.cache/' \
  --exclude 'build/' \
  --exclude 'sync/' \
  --exclude '*.userdb/' \
  --exclude 'user.yaml' \
  --exclude 'installation.yaml' \
  --exclude 'scripts/' \
  --exclude 'README.md' \
  --exclude 'LICENSE' \
  --exclude '.gitignore' \
  --exclude '.gitattributes' \
  "$ROOT/" "$dest/"
rsync -a "$local_dir/" "$dest/"

echo "已渲染到 $dest"
