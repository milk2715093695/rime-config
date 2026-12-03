#!/bin/sh
# 校验仓库内容：词库、绝对路径、语法模型、上游基线；--build 额外构建。
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
USER_DIR=${RIME_USER_DIR:-$HOME/Library/Rime}

fail=0
record_failure() { echo "$1"; fail=1; }
resolve() { python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"; }

if [ ! -d .cache/upstreams ]; then
  record_failure "缺少 .cache/upstreams，先运行 scripts/fetch-dicts.py"
else
  python3 scripts/fetch-dicts.py --check || record_failure "词库与 upstream.lock 不一致"
  python3 scripts/check-baseline.py || record_failure "上游基线与 upstream.lock 不一致"
fi

if git grep -nE '/Users/|/home/[^/]+/' -- '*.yaml' '*.lua'; then
  record_failure "跟踪文件中发现绝对路径"
fi

build=0
[ "${1:-}" = "--build" ] && build=1

gram=$USER_DIR/zh-moqi.gram
if [ -f "$gram" ]; then
  python3 - "$ROOT/upstream.lock" "$gram" <<'PY' || fail=1
import hashlib
import sys

try:
    import tomllib
except ModuleNotFoundError:
    sys.exit("需要 Python 3.11+（缺少 tomllib）")

from pathlib import Path

lock = tomllib.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
expected = lock["grammar"]["sha256"]
actual = hashlib.sha256(Path(sys.argv[2]).read_bytes()).hexdigest()
if actual != expected:
    sys.exit(f"zh-moqi.gram 校验失败：期望 {expected}，实际 {actual}")
PY
elif [ "$build" -eq 1 ]; then
  record_failure "缺少 zh-moqi.gram，按 upstream.lock 下载后重试"
else
  echo "提示：无 zh-moqi.gram，跳过语法模型校验"
fi

if [ "$build" -eq 0 ]; then
  [ "$fail" -eq 0 ] && echo "校验通过"
  exit "$fail"
fi

if [ ! -d "$USER_DIR" ]; then
  record_failure "用户目录不存在：$USER_DIR"
  exit 1
fi
echo "构建目录：$USER_DIR"

if [ "$(resolve "$USER_DIR")" != "$(resolve "$HOME/Library/Rime")" ]; then
  record_failure "RIME_USER_DIR 与 ~/Library/Rime 不是同一目录，Squirrel 不会构建到这里"
  exit 1
fi

missing=$(python3 - "$USER_DIR" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
missing = []
for name in ("rime_ice", "melt_eng"):
    path = root / f"{name}.dict.yaml"
    if not path.exists():
        missing.append(str(path))
        continue
    match = re.search(r"^import_tables:[ \t]*\n((?:[ \t]+-[ \t]+.*\n)+)", path.read_text(encoding="utf-8"), re.M)
    if not match:
        continue
    for line in match.group(1).splitlines():
        table = line.split("-", 1)[1].split("#", 1)[0].strip()
        file = root / (table if table.endswith(".yaml") else f"{table}.dict.yaml")
        if not file.exists():
            missing.append(str(file))
print("\n".join(missing))
PY
)

if [ -n "$missing" ]; then
  echo "私有层未合并，缺少以下词表，跳过构建："
  echo "$missing" | sed 's/^/  /'
  [ "$fail" -eq 0 ] && echo "校验通过（未构建）"
  exit "$fail"
fi

squirrel=${SQUIRREL_BIN:-}
if [ -z "$squirrel" ]; then
  for candidate in \
    "/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel" \
    "/Applications/Squirrel.app/Contents/MacOS/Squirrel"
  do
    if [ -x "$candidate" ]; then
      squirrel=$candidate
      break
    fi
  done
fi
[ -n "$squirrel" ] || { echo "找不到 Squirrel，可用 SQUIRREL_BIN 指定"; exit 1; }

( cd "$USER_DIR" && "$squirrel" --build ) || record_failure "Squirrel 构建失败"

build_dir=$USER_DIR/build
for name in rime_ice double_pinyin_flypy radical_pinyin melt_eng; do
  [ -f "$build_dir/$name.schema.yaml" ] || record_failure "构建缺少 $name.schema.yaml"
done

for name in rime_ice double_pinyin_flypy; do
  schema="$build_dir/$name.schema.yaml"
  [ -f "$schema" ] || continue
  grep -q 'language: "zh-moqi"' "$schema" || record_failure "$name 未启用语法模型"
  grep -q 'non_collocation_penalty: "-4"' "$schema" || record_failure "$name 的语法惩罚值不是 -4"
  grep -q 'cold_word_drop' "$schema" || record_failure "$name 未应用 cold_word_drop"
  grep -q 'navigator' "$schema" || record_failure "$name 未应用 navigator"
done

grep -A1 '^schema_list:' "$build_dir/default.yaml" | grep -q 'double_pinyin_flypy' \
  || record_failure "默认方案顺序不是双拼在前"

[ "$fail" -eq 0 ] && echo "校验通过"
exit "$fail"
