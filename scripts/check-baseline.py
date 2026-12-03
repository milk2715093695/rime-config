#!/usr/bin/env python3
"""对比本地基线文件与 upstream.lock 的雾凇 commit，报告未记录的漂移。

只比较声明为“上游原样”的文件；default.yaml 忽略 config_version 一行。
"""

import subprocess
import sys

try:
    import tomllib
except ModuleNotFoundError:
    sys.exit("错误：需要 Python 3.11+（缺少 tomllib）")

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".cache" / "upstreams" / "rime-ice"
EXTRA = {"default.yaml", "symbols_v.yaml", "symbols_caps_v.yaml"}
KEPT_SCHEMAS = {
    "rime_ice.schema.yaml",
    "double_pinyin_flypy.schema.yaml",
    "radical_pinyin.schema.yaml",
    "melt_eng.schema.yaml",
}
# 冷词表是插件运行时数据，不属于上游基线。
IGNORED = {"lua/cold_word_drop/drop_words.lua", "lua/cold_word_drop/hide_words.lua", "lua/cold_word_drop/reduce_freq_words.lua"}


def git(*args: str) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(["git", "-C", str(CACHE), *args], capture_output=True)


def normalize(path: str, data: bytes) -> bytes:
    data = data.replace(b"\r\n", b"\n")
    if path == "default.yaml":
        return b"".join(line for line in data.splitlines(keepends=True) if not line.startswith(b"config_version:"))
    return data


def is_baseline(path: str) -> bool:
    if path.endswith(".schema.yaml"):
        return path in KEPT_SCHEMAS
    return (path in EXTRA or path.startswith("lua/") or path.startswith("opencc/")) and path not in IGNORED


def main() -> None:
    lock = tomllib.loads((ROOT / "upstream.lock").read_text(encoding="utf-8"))
    sha = lock["rime-ice"]["commit"]
    listed = git("ls-tree", "-r", "--name-only", sha)
    if listed.returncode:
        sys.exit(f"错误：无法读取 {CACHE} 的 {sha}")

    drift: list[str] = []
    skipped = 0
    for path in sorted(p for p in listed.stdout.decode().splitlines() if is_baseline(p)):
        local = ROOT / path
        blob = git("show", f"{sha}:{path}")
        if blob.returncode:
            skipped += 1
            continue
        if not local.exists():
            drift.append(f"{path}（本地缺失）")
        elif normalize(path, blob.stdout) != normalize(path, local.read_bytes()):
            drift.append(path)

    if skipped:
        print(f"提示：缓存缺少 {skipped} 个文件，跳过对比")
    if drift:
        print("以下文件与 upstream.lock 不一致（有意修改请记录，否则是漂移）：")
        for path in drift:
            print(f"  {path}")
        sys.exit(1)


if __name__ == "__main__":
    main()
