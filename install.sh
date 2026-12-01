#!/usr/bin/env bash
# agent-n 一键安装脚本
# 用法：
#   curl -fsSL https://raw.githubusercontent.com/jdyebdk827/agent-n/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- --agents workbuddy,codex,claude
#   curl -fsSL .../install.sh | bash -s -- --dir /custom/skills/root
#   bash install.sh --local-src /path/to/agent-n-repo   # 离线/受限网络：用本地仓库安装
#   curl -fsSL .../install.sh | bash -s -- --uninstall
set -euo pipefail

REPO_OWNER="${AGENT_N_REPO_OWNER:-jdyebdk827}"
REPO_NAME="${AGENT_N_REPO_NAME:-agent-n}"
BRANCH="${AGENT_N_BRANCH:-main}"
RAW_BASE="https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${BRANCH}"
SOURCE_DIR="${HOME}/.agent-n/skill"          # 统一源，所有 agent 软链到这里
AGENTS="workbuddy,codex,claude,agy"           # 默认全部
UNINSTALL=0
CUSTOM_DIR=""
LOCAL_SRC=""

log() { printf '\033[0;36m[agent-n]\033[0m %s\n' "$*"; }
warn() { printf '\033[0;33m[agent-n]\033[0m %s\n' "$*" >&2; }
err() { printf '\033[0;31m[agent-n]\033[0m %s\n' "$*" >&2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --agents) AGENTS="${2:-}"; shift 2 ;;
    --dir) CUSTOM_DIR="${2:-}"; shift 2 ;;
    --uninstall) UNINSTALL=1; shift ;;
    --local-src) LOCAL_SRC="${2:-}"; shift 2 ;;
    --source-dir) SOURCE_DIR="${2:-}"; shift 2 ;;
    -h|--help)
      sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) warn "未知参数：$1"; shift ;;
  esac
done

IFS=',' read -r -a AGENT_LIST <<< "$AGENTS"

# 软链目标目录：仅安装用户点名且目录可用的 agent
target_dirs() {
  local agent="$1"
  case "$agent" in
    workbuddy) echo "${HOME}/.workbuddy/skills" ;;
    codex)     echo "${HOME}/.codex/skills" ;;
    claude)    echo "${HOME}/.claude/skills" ;;
    agy)       echo "${HOME}/.gemini/antigravity-cli/skills" ;;
    *)         echo "" ;;
  esac
}

do_uninstall() {
  log "卸载 agent-n ..."
  for a in "${AGENT_LIST[@]}"; do
    d="$(target_dirs "$a")"
    [ -n "$d" ] || continue
    if [ -L "$d/agent-n" ]; then
      rm -f "$d/agent-n" && log "已移除软链：$d/agent-n"
    elif [ -d "$d/agent-n" ]; then
      warn "$d/agent-n 是实体目录（非本脚本软链），未删除，请手动处理"
    fi
  done
  if [ -d "${HOME}/.agent-n" ]; then
    rm -rf "${HOME}/.agent-n" && log "已删除统一源：${HOME}/.agent-n"
  fi
  log "卸载完成"
}

download_skill() {
  local files=(
    "SKILL.md"
    "references/workbuddy.md"
    "references/multi-cli.md"
    "references/learnings.md"
    "agents/openai.yaml"
    "_user_meta.json"
  )

  # 离线/受限网络：从本地仓库的 agent-n/ 目录复制
  if [ -n "$LOCAL_SRC" ]; then
    local from="${LOCAL_SRC%/}/agent-n"
    if [ ! -d "$from" ]; then from="$LOCAL_SRC"; fi
    log "从本地源复制 skill：${from}"
    [ -d "$from" ] || { err "本地源不存在：$from"; exit 1; }
    mkdir -p "$SOURCE_DIR"
    cp -R "$from/." "$SOURCE_DIR/"
    log "复制完成"
    return
  fi

  log "下载脱敏版 skill 到 ${SOURCE_DIR} ..."
  mkdir -p "$SOURCE_DIR/references" "$SOURCE_DIR/agents"
  for f in "${files[@]}"; do
    local url="${RAW_BASE}/agent-n/${f}"
    local dest="${SOURCE_DIR}/${f}"
    if command -v curl >/dev/null 2>&1; then
      curl -fsSL --retry 2 "$url" -o "$dest" || { err "下载失败：$url"; exit 1; }
    elif command -v wget >/dev/null 2>&1; then
      wget -q "$url" -O "$dest" || { err "下载失败：$url"; exit 1; }
    else
      err "需要 curl 或 wget 之一"; exit 1
    fi
  done
  log "下载完成（6 个文件）"
}

link_into() {
  local d="$1" mode="${2:-link}"
  if [ -n "$CUSTOM_DIR" ]; then d="$CUSTOM_DIR"; fi
  mkdir -p "$d"
  local link="$d/agent-n"
  if [ -L "$link" ]; then
    rm -f "$link"
  elif [ -d "$link" ]; then
    mv "$link" "${link}.bak.$(date +%s)"
    log "已备份旧目录：${link}.bak.*"
  fi
  if [ "$mode" = "copy" ]; then
    # WorkBuddy 的技能扫描不跟随软链，必须放实体目录（实测 2026-12-02）
    cp -R "$SOURCE_DIR" "$link"
    log "已复制实体目录：$link （该 agent 的技能扫描不跟随软链）"
  else
    ln -s "$SOURCE_DIR" "$link"
    log "已软链：$link -> $SOURCE_DIR"
  fi
}

if [ "$UNINSTALL" -eq 1 ]; then
  do_uninstall
  exit 0
fi

download_skill

for a in "${AGENT_LIST[@]}"; do
  if [ "$a" = "agy" ]; then
    # agy 认两个官方目录，且都不跟随软链：CLI 用户技能和跨界面全局
    link_into "${HOME}/.gemini/antigravity-cli/skills" copy
    link_into "${HOME}/.gemini/config/skills" copy
    continue
  fi
  d="$(target_dirs "$a")"
  if [ -z "$d" ]; then
    warn "未知 agent：$a，跳过"
    continue
  fi
  if [ "$a" = "workbuddy" ]; then
    link_into "$d" copy
  else
    link_into "$d" link
  fi
done

echo
log "安装完成。"
log "唤起方式：WorkBuddy 输入 /agent-n @codex 你的任务；其他 agent 用 \$agent-n @codex 你的任务"
log "装完请新开对话窗口（或重启 agent），否则当前会话扫不到新 skill"
log "卸载：curl -fsSL ${RAW_BASE}/install.sh | bash -s -- --uninstall"
