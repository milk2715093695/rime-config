#!/usr/bin/env python3
"""按 upstream.lock 与 dict-mapping.toml 从上游仓库生成词库文件。

只生成可再生的上游词库；个人词库放在仓库之外，按需链接进来。
"""

from __future__ import annotations

import argparse
import subprocess
import sys
import time

try:
    import tomllib
except ModuleNotFoundError:
    sys.exit("错误：需要 Python 3.11+（缺少 tomllib）")
from collections import Counter
from pathlib import Path
from typing import NamedTuple

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".cache" / "upstreams"
RETRIES = 3


class Entry(NamedTuple):
    repo: str
    src: str
    dest: str
    name: str | None = None
    newline: bool = False


def run(cmd: list[str], cwd: Path, *, check: bool = True) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(cmd, cwd=cwd, check=check, capture_output=True)


def ensure_repo(name: str, url: str) -> Path:
    repo = CACHE / name
    if (repo / ".git").exists():
        origin = run(["git", "remote", "get-url", "origin"], repo).stdout.decode().strip()
        if origin != url:
            sys.exit(f"错误：{repo} 的来源是 {origin}，与 upstream.lock 的 {url} 不一致")
        return repo

    CACHE.mkdir(parents=True, exist_ok=True)
    result = run(
        ["git", "clone", "--filter=blob:none", "--no-checkout", "--quiet", url, str(repo)],
        cwd=ROOT,
        check=False,
    )
    if result.returncode:
        sys.exit(f"错误：clone {url} 失败：{result.stderr.decode(errors='replace').strip()}")
    return repo


def ensure_commit(repo: Path, sha: str) -> None:
    if _has_commit(repo, sha):
        return

    run(["git", "fetch", "--quiet", "--filter=blob:none", "origin", "+refs/heads/*:refs/remotes/origin/*"], repo)
    if not _has_commit(repo, sha):
        sys.exit(f"错误：{repo.name} 中找不到 commit {sha}")


def _has_commit(repo: Path, sha: str) -> bool:
    return run(["git", "cat-file", "-e", f"{sha}^{{commit}}"], repo, check=False).returncode == 0


def show(repo: Path, sha: str, path: str) -> bytes:
    # promisor 拉取可能因网络抖动失败，重试几次。
    error = ""
    for attempt in range(RETRIES):
        result = run(["git", "show", f"{sha}:{path}"], repo, check=False)
        if not result.returncode:
            return result.stdout
        error = result.stderr.decode(errors="replace").strip()
        if attempt + 1 < RETRIES:
            time.sleep(1)
    sys.exit(f"错误：{repo.name}@{sha[:7]} 无法读取 {path}：{error}")


def list_dir(repo: Path, sha: str, path: str, suffix: str) -> list[str]:
    out = run(["git", "ls-tree", "-r", "--name-only", sha, path], repo).stdout
    return [line for line in out.decode().splitlines() if line.endswith(suffix)]


def transform(data: bytes, name: str | None, newline: bool) -> bytes:
    if name is not None:
        lines = data.decode("utf-8").splitlines(keepends=True)
        for index, line in enumerate(lines):
            if line.startswith("name:"):
                lines[index] = f"name: {name}\n"
                break
        else:
            sys.exit(f"错误：文件中没有 name: 字段，无法改名为 {name}")
        data = "".join(lines).encode("utf-8")

    if newline and not data.endswith(b"\n"):
        data += b"\n"
    return data


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="只检查差异，不写文件")
    parser.add_argument("--commit", metavar="NAME=SHA", help="临时使用指定 commit，不改 upstream.lock")
    args = parser.parse_args()
    check = args.check

    lock = tomllib.loads((ROOT / "upstream.lock").read_text(encoding="utf-8"))
    if args.commit:
        name, _, sha = args.commit.partition("=")
        if not name or not sha or name not in lock:
            sys.exit(f"错误：--commit 需要 upstream.lock 中的 NAME=SHA，收到 {args.commit}")
        lock[name]["commit"] = sha
    mapping = tomllib.loads((ROOT / "scripts/dict-mapping.toml").read_text(encoding="utf-8"))
    map_entries = mapping.get("map", [])
    dir_entries = mapping.get("map_dir", [])

    entries = [
        Entry(e["repo"], e["from"], e["to"], e.get("name"), e.get("newline", False))
        for e in map_entries
    ]

    repos: dict[str, Path] = {}
    for name in {e["repo"] for e in map_entries + dir_entries}:
        repos[name] = ensure_repo(name, lock[name]["repo"])
        ensure_commit(repos[name], lock[name]["commit"])

    for e in dir_entries:
        srcs = list_dir(repos[e["repo"]], lock[e["repo"]]["commit"], e["from"], ".dict.yaml")
        if not srcs:
            sys.exit(f"错误：{e['repo']} 的 {e['from']} 下没有 .dict.yaml")
        entries += [Entry(e["repo"], src, f"{e['to']}/{Path(src).name}") for src in srcs]

    dupes = [dest for dest, count in Counter(e.dest for e in entries).items() if count > 1]
    if dupes:
        sys.exit(f"错误：映射目标重复：{sorted(dupes)}")

    changed = 0
    for entry in entries:
        data = transform(show(repos[entry.repo], lock[entry.repo]["commit"], entry.src), entry.name, entry.newline)
        target = ROOT / entry.dest
        if target.exists() and target.read_bytes() == data:
            continue

        changed += 1
        if not check:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        print(f"{'待更新' if check else '更新'} {entry.dest}")

    print(f"{'需要更新' if check else '已更新'} {changed} 个文件，共 {len(entries)} 个")
    if check and changed:
        sys.exit(1)


if __name__ == "__main__":
    main()
