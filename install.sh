#!/usr/bin/env bash
# batcave bootstrap for Linux and macOS. This file contains NO secrets.
#
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/cxbrucewayen/batcave-bootstrap/main/install.sh)"
#   bash install.sh --role desktop --device my-laptop
#
# 1. Installs into ~/.local (no sudo): Node.js LTS, GitHub CLI, chezmoi — every download checksum-verified.
# 2. GitHub login (browser) → clones the private batcave repo.
# 3. Unlocks the vault with the master password (typed by the user, never by an AI).
# 4. Applies the configuration and runs a health check.
# Safe to re-run at any time.
#
# Exit codes: 0 done · 3 the user must do something (see message), then run again · other = error
set -euo pipefail

REPO="cxbrucewayen/batcave"
ROLE=""
DEVICE=""
NODE_MAJOR=22
MIN_CHEZMOI="2.75.0"
BIN="$HOME/.local/bin"
SHARE="$HOME/.local/share/batcave"

usage() {
  cat <<'EOF'
用法: install.sh [--role desktop|hub|compute|micro] [--device 名字] [--repo owner/name]
  --role    机器类型：desktop=日常电脑 hub=中枢服务器 compute=计算节点 micro=小VPS
  --device  这台机器的名字（默认用主机名）
  --repo    batcave 仓库（默认 cxbrucewayen/batcave）
没有终端时（例如由 AI 助手运行）必须给出 --role。
退出码：0 完成；3 需要你本人操作（按提示做完后重新运行本脚本）；其他 = 出错
EOF
}

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
need_human() { printf '\n✋ %s\n' "$*" >&2; exit 3; }

while [ $# -gt 0 ]; do
  case "$1" in
    --role) ROLE=${2:-}; shift 2 ;;
    --device) DEVICE=${2:-}; shift 2 ;;
    --repo) REPO=${2:-}; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "不认识的参数：$1" ;;
  esac
done
case "$ROLE" in "" | desktop | hub | compute | micro) ;; *) die "--role 只能是 desktop / hub / compute / micro" ;; esac

has_tty() { { : </dev/tty; } 2>/dev/null; }

case "$(uname -s)" in
  Linux) OS=linux ;;
  Darwin) OS=darwin ;;
  *) die "这个脚本只支持 Linux 和 macOS（Windows 请用 install.ps1）" ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) ARCH=amd64 ;;
  aarch64 | arm64) ARCH=arm64 ;;
  *) die "不支持的 CPU 架构：$(uname -m)" ;;
esac

command -v curl >/dev/null 2>&1 || die "需要 curl，请先安装"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/batcave-install.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$BIN" "$SHARE"
export PATH="$BIN:$PATH"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# verify FILE SUMS_FILE — stop if the checksum doesn't match
verify() {
  local name expected actual
  name=$(basename "$1")
  expected=$(awk -v n="$name" '$2 == n || $2 == "*" n { print $1; exit }' "$2")
  [ -n "$expected" ] || die "校验文件里找不到 $name，已停止"
  actual=$(sha256_of "$1")
  [ "$expected" = "$actual" ] || die "$name 校验失败（下载不完整或被篡改），已停止"
}

download() { curl -fsSL --retry 3 --connect-timeout 20 -o "$2" "$1" || die "下载失败：$1"; }

# latest_tag owner/repo → vX.Y.Z (follows the /releases/latest redirect; no API rate limit)
latest_tag() {
  local url
  url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest") || die "查不到 $1 的最新版本"
  printf '%s' "${url##*/}"
}

# version_ge A B → true if A >= B (x.y.z)
version_ge() {
  local IFS=.
  local -a a b
  read -r -a a <<<"$1"
  read -r -a b <<<"$2"
  local i x y
  for i in 0 1 2; do
    x=${a[$i]:-0}
    y=${b[$i]:-0}
    if ((10#$x > 10#$y)); then return 0; fi
    if ((10#$x < 10#$y)); then return 1; fi
  done
  return 0
}

ensure_git() {
  if command -v git >/dev/null 2>&1; then return; fi
  [ "$OS" = darwin ] && need_human "需要先装 git：在终端运行 xcode-select --install，装完后重新运行本脚本"
  if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    say "安装 git"
    if command -v apt-get >/dev/null 2>&1; then
      sudo apt-get update -qq && sudo apt-get install -y -qq git
    elif command -v dnf >/dev/null 2>&1; then
      sudo dnf install -y -q git
    fi
  fi
  command -v git >/dev/null 2>&1 || die "需要 git，但这台机器没装、也没有免密 sudo。请让管理员装好 git 后重新运行"
}

ensure_node() {
  if command -v node >/dev/null 2>&1; then
    local v
    v=$(node -p 'process.versions.node' 2>/dev/null || echo 0)
    if [ "${v%%.*}" -ge 20 ] 2>/dev/null; then
      say "Node.js $v 已安装"
      return
    fi
  fi
  say "安装 Node.js $NODE_MAJOR（装到 ~/.local，不需要 sudo）"
  local narch file dir base="https://nodejs.org/dist/latest-v${NODE_MAJOR}.x"
  [ "$ARCH" = amd64 ] && narch=x64 || narch=arm64
  download "$base/SHASUMS256.txt" "$TMP/node-sums.txt"
  file=$(awk -v s="-${OS}-${narch}.tar.gz" 'index($2, s) && $2 ~ /^node-v/ { print $2; exit }' "$TMP/node-sums.txt")
  [ -n "$file" ] || die "找不到适合这台机器的 Node.js 安装包"
  download "$base/$file" "$TMP/$file"
  verify "$TMP/$file" "$TMP/node-sums.txt"
  dir="$SHARE/${file%.tar.gz}"
  rm -rf "$dir"
  mkdir -p "$dir"
  tar -xzf "$TMP/$file" -C "$dir" --strip-components=1
  for b in node npm npx corepack; do
    if [ -e "$dir/bin/$b" ]; then ln -sf "$dir/bin/$b" "$BIN/$b"; fi
  done
  hash -r
  say "Node.js $(node -p 'process.versions.node') 已安装"
}

ensure_gh() {
  if command -v gh >/dev/null 2>&1; then
    say "GitHub CLI 已安装"
    return
  fi
  say "安装 GitHub CLI"
  local tag v file sums
  tag=$(latest_tag cli/cli)
  v=${tag#v}
  sums="gh_${v}_checksums.txt"
  if [ "$OS" = linux ]; then file="gh_${v}_linux_${ARCH}.tar.gz"; else file="gh_${v}_macOS_${ARCH}.zip"; fi
  download "https://github.com/cli/cli/releases/download/$tag/$file" "$TMP/$file"
  download "https://github.com/cli/cli/releases/download/$tag/$sums" "$TMP/$sums"
  verify "$TMP/$file" "$TMP/$sums"
  mkdir -p "$TMP/gh"
  if [ "$OS" = linux ]; then tar -xzf "$TMP/$file" -C "$TMP/gh"; else (cd "$TMP/gh" && unzip -q "$TMP/$file"); fi
  install -m 755 "$TMP"/gh/*/bin/gh "$BIN/gh"
  hash -r
}

ensure_chezmoi() {
  if command -v chezmoi >/dev/null 2>&1; then
    local have
    have=$(chezmoi --version | sed -n 's/^chezmoi version v\([0-9][0-9.]*\).*/\1/p')
    if [ -n "$have" ] && version_ge "$have" "$MIN_CHEZMOI"; then
      say "chezmoi $have 已安装"
      return
    fi
  fi
  say "安装 chezmoi"
  local tag v file sums
  tag=$(latest_tag twpayne/chezmoi)
  v=${tag#v}
  file="chezmoi_${v}_${OS}_${ARCH}.tar.gz"
  sums="chezmoi_${v}_checksums.txt"
  download "https://github.com/twpayne/chezmoi/releases/download/$tag/$file" "$TMP/$file"
  download "https://github.com/twpayne/chezmoi/releases/download/$tag/$sums" "$TMP/$sums"
  verify "$TMP/$file" "$TMP/$sums"
  mkdir -p "$TMP/cz"
  tar -xzf "$TMP/$file" -C "$TMP/cz"
  install -m 755 "$TMP/cz/chezmoi" "$BIN/chezmoi"
  hash -r
}

is_github_repo() {
  case "$REPO" in /* | file://* | ./* | ../*) return 1 ;; *) return 0 ;; esac
}

ensure_github_login() {
  is_github_repo || return 0
  if gh auth status -h github.com >/dev/null 2>&1; then
    say "GitHub 已登录"
  else
    say "登录 GitHub：下面会出现一个 8 位验证码。用浏览器（手机也行）打开 https://github.com/login/device 输入它并授权"
    gh auth login -h github.com -p https -w || need_human "GitHub 登录没有完成。完成后重新运行本脚本"
  fi
  gh auth setup-git -h github.com >/dev/null
}

write_shim() {
  # Same content as home/dot_local/bin/executable_cave.tmpl, so `cave` works before the first apply.
  cat >"$BIN/cave" <<EOF
#!/bin/sh
# batcave: shim for the cave CLI (managed by chezmoi)
NODE=\$(command -v node 2>/dev/null || true)
[ -n "\$NODE" ] || NODE="\$HOME/.local/bin/node"
exec "\$NODE" "$1/cli/cave.mjs" "\$@"
EOF
  chmod 755 "$BIN/cave"
}

# ---------------------------------------------------------------------------
ensure_git
ensure_node
ensure_gh
ensure_chezmoi
ensure_github_login

# Role/device reach the chezmoi config template through env vars (see home/.chezmoi.toml.tmpl).
[ -n "$ROLE" ] && export BATCAVE_ROLE="$ROLE"
if [ -n "$DEVICE" ]; then
  export BATCAVE_DEVICE="$DEVICE"
elif ! has_tty && [ ! -f "$HOME/.config/chezmoi/chezmoi.toml" ]; then
  export BATCAVE_DEVICE="$(hostname -s 2>/dev/null || hostname)"
fi
if [ -z "${BATCAVE_ROLE:-}" ] && ! has_tty && [ ! -f "$HOME/.config/chezmoi/chezmoi.toml" ]; then
  die "没有终端可以提问。请加上 --role desktop|hub|compute|micro（可选 --device 名字）"
fi

SRC=$(chezmoi source-path 2>/dev/null || true)
if [ -n "$SRC" ] && [ -d "$SRC" ]; then
  say "batcave 仓库已在本机，拉取最新版本"
  chezmoi git -- pull --ff-only --quiet || die "拉取失败（本机仓库有改动？）运行 cave status 查看"
  chezmoi init || die "生成本机配置失败"
else
  say "下载 batcave 仓库"
  chezmoi init "$REPO" || die "下载 batcave 仓库失败"
fi

WT=$(git -C "$(chezmoi source-path)" rev-parse --show-toplevel)
[ -f "$WT/cli/cave.mjs" ] && [ -d "$WT/vault" ] ||
  die "这台电脑的 chezmoi 已经在管理另一个仓库（$WT），batcave 暂时不能和它共用"
# Only bootstrap the shim; afterwards chezmoi owns it (rewriting it would make chezmoi
# think the user edited it, e.g. when umask makes chezmoi write 775 instead of 755).
[ -e "$BIN/cave" ] || write_shim "$WT"

say "解锁保险箱（需要主密码）"
set +e
node "$WT/cli/cave.mjs" unlock
rc=$?
set -e
case $rc in
  0) ;;
  2) die "主密码不对。重新运行本脚本再试" ;;
  3) need_human "下一步需要你本人输入主密码：打开一个新的终端窗口，运行  $BIN/cave unlock  ，在提示处输入（屏幕不显示）。完成后重新运行本脚本。" ;;
  *) die "解锁失败" ;;
esac

say "应用配置"
chezmoi apply || die "应用配置失败，运行 $BIN/cave doctor 查看"

say "体检"
set +e
node "$WT/cli/cave.mjs" doctor
rc=$?
set -e
if [ $rc -eq 0 ]; then
  printf '\n🦇 batcave 安装完成。新开一个终端窗口，cave 命令和环境变量就能用了。\n'
fi
exit $rc
