#!/bin/sh
# 同步上游：更新 upstream.lock 的 commit 与日期，并重新生成词库。
# schema/lua/opencc 不自动更新；升级后按 README 手动 diff。
# 用法: scripts/sync.sh ice|frost
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

case "${1:-}" in
  ice) section=rime-ice ;;
  frost) section=rime-frost ;;
  *) echo "用法: scripts/sync.sh ice|frost"; exit 2 ;;
esac

info=$(mktemp)
trap 'rm -f "$info"' 0
python3 - "$ROOT/upstream.lock" "$section" > "$info" <<'PY'
import sys

try:
    import tomllib
except ModuleNotFoundError:
    sys.exit("需要 Python 3.11+（缺少 tomllib）")

from pathlib import Path

lock = tomllib.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
entry = lock[sys.argv[2]]
print(entry["repo"])
print(entry["branch"])
print(entry["commit"])
PY
repo=$(sed -n '1p' "$info")
branch=$(sed -n '2p' "$info")
old=$(sed -n '3p' "$info")

new=$(git ls-remote "$repo" "refs/heads/$branch" | awk 'NR == 1 { print $1 }')
if [ -z "$new" ]; then
  echo "无法读取 $repo 的 $branch"
  exit 1
fi
if [ "$new" = "$old" ]; then
  echo "$section 已是最新 ($old)"
  exit 0
fi

echo "$section: $old -> $new"

python3 "$ROOT/scripts/fetch-dicts.py" --commit "$section=$new"

python3 - "$ROOT/upstream.lock" "$section" "$new" <<'PY'
import re
import sys
from datetime import date
from pathlib import Path

path, section, commit = sys.argv[1:4]
text = Path(path).read_text(encoding="utf-8")
section_re = rf'\[{re.escape(section)}\][^\[]*?'


def replace_field(text: str, field: str, value: str) -> str:
    pattern = rf'({section_re}{field} = ")[^"]*(")'
    text, count = re.subn(pattern, rf'\g<1>{value}\g<2>', text, count=1)
    if count != 1:
        sys.exit(f"upstream.lock 中找不到 [{section}] 的 {field}")
    return text


text = replace_field(text, "commit", commit)
text = replace_field(text, "synced", date.today().isoformat())
Path(path).write_text(text, encoding="utf-8")
PY

echo "下一步: scripts/verify.sh --build，然后提交 sync 记录"
