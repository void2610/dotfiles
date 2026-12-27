#!/bin/bash
set -e

DOTFILES_DIR="${HOME}/dotfiles"
BACKUP_DIR="${HOME}/backup"
BACKUP_RUN_DIR=""
AGENT_HOME_SKIPPED=0

if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != "--agents-only" ]; }; then
  echo "使い方: $0 [--agents-only]" >&2
  exit 2
fi

link_config() {
  local relative_target="$1" relative_source="$2" protect_existing="${3:-0}"
  local target="${HOME}/${relative_target}" source="${DOTFILES_DIR}/${relative_source}"
  local backup_target=""

  if [ ! -e "${source}" ]; then
    echo "リンク元が見つかりません: ${source}" >&2
    return 1
  fi

  if [ -L "${target}" ] && [ "${target}" -ef "${source}" ]; then
    echo "既にリンク済み: ${target}"
    return 0
  fi

  if [ -e "${target}" ] || [ -L "${target}" ]; then
    if [ "${protect_existing}" -eq 1 ]; then
      echo "既存の ${target} を維持します。共有設定が必要なら既存設定へ設定項目だけを反映してください。" >&2
      AGENT_HOME_SKIPPED=1
      return 0
    fi
    if [ -z "${BACKUP_RUN_DIR}" ]; then
      mkdir -p "${BACKUP_DIR}"
      BACKUP_RUN_DIR="$(mktemp -d "${BACKUP_DIR}/dotfiles.XXXXXXXX")"
    fi
    backup_target="${BACKUP_RUN_DIR}/${relative_target}"
    mkdir -p "$(dirname "${backup_target}")"
    echo "既存の ${target} を ${backup_target} に退避します..."
    mv "${target}" "${backup_target}"
  fi

  mkdir -p "$(dirname "${target}")"
  echo "シンボリックリンクを作成: ${target} -> ${source}"
  if ! ln -s "${source}" "${target}"; then
    if [ -n "${backup_target}" ] && [ ! -e "${target}" ] && [ ! -L "${target}" ]; then
      mv "${backup_target}" "${target}"
    fi
    return 1
  fi
}

link_agent_home() {
  local relative_home="$1"
  shift
  local target="${HOME}/${relative_home}" entry
  if [ -L "${target}" ]; then
    if [ "${target}" -ef "${DOTFILES_DIR}/${relative_home}" ]; then
      echo "既存のディレクトリリンクを維持: ${target}（履歴や認証情報は移動しません）"
    else
      echo "別の場所にリンクされている ${target} は変更しません。" >&2
      AGENT_HOME_SKIPPED=1
    fi
    return 0
  fi
  if [ -e "${target}" ] && [ ! -d "${target}" ]; then
    echo "ディレクトリではない ${target} は変更しません。" >&2
    AGENT_HOME_SKIPPED=1
    return 0
  fi
  # 会話や認証情報が Git 作業ツリー内に作成されないよう、エージェントホームは実体のままにする。
  mkdir -p "${target}"
  for entry in "$@"; do
    link_config "${relative_home}/${entry}" "${relative_home}/${entry}" 1
  done
}

if [ "$#" -eq 0 ]; then
  link_config ".config" ".config"
fi
link_agent_home ".claude" CLAUDE.md agents hooks mods notify.sh settings.json skills statusline.py statusline.sh
link_agent_home ".codex" config.toml rules skills

if [ "$#" -eq 0 ]; then
  link_config ".markdownlint-cli2.jsonc" ".markdownlint-cli2.jsonc"
  # macOS の lazygit は ~/.config/lazygit よりこのパスを優先する。
  link_config "Library/Application Support/lazygit/config.yml" ".config/lazygit/config.yml"
elif [ "${AGENT_HOME_SKIPPED}" -eq 1 ]; then
  exit 1
fi
