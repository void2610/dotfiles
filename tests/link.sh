#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

prepare_sources() {
  mkdir -p "${HOME}/dotfiles"/.claude/{agents,hooks,mods,skills} \
    "${HOME}/dotfiles"/.codex/{rules,skills} "${HOME}/dotfiles/.config/lazygit"
  touch "${HOME}/dotfiles"/.claude/{CLAUDE.md,notify.sh,settings.json,statusline.py,statusline.sh} \
    "${HOME}/dotfiles/.codex/config.toml" "${HOME}/dotfiles/.markdownlint-cli2.jsonc" \
    "${HOME}/dotfiles/.config/lazygit/config.yml"
}

export HOME="${TMP}/home"
prepare_sources
mkdir -p "${HOME}/backup/.config" "${HOME}/.config" \
  "${HOME}/Library/Application Support/lazygit"
printf old-backup > "${HOME}/backup/.config/sentinel"
printf local-config > "${HOME}/.config/sentinel"
printf local-lazygit > "${HOME}/Library/Application Support/lazygit/config.yml"

bash "${ROOT}/link.sh"
[ "$(cat "${HOME}/backup/.config/sentinel")" = old-backup ]
BACKUP=( "${HOME}/backup"/dotfiles.* )
[ "${#BACKUP[@]}" -eq 1 ]
[ "$(cat "${BACKUP[0]}/.config/sentinel")" = local-config ]
[ "$(cat "${BACKUP[0]}/Library/Application Support/lazygit/config.yml")" = local-lazygit ]
[ ! -L "${HOME}/.claude" ]
[ ! -L "${HOME}/.codex" ]
[ "${HOME}/.claude/settings.json" -ef "${HOME}/dotfiles/.claude/settings.json" ]
[ "${HOME}/.codex/config.toml" -ef "${HOME}/dotfiles/.codex/config.toml" ]
printf synthetic-session > "${HOME}/.claude/session"
[ ! -e "${HOME}/dotfiles/.claude/session" ]
bash "${ROOT}/link.sh"
BACKUP=( "${HOME}/backup"/dotfiles.* )
[ "${#BACKUP[@]}" -eq 1 ]
[ "$(cat "${HOME}/.claude/session")" = synthetic-session ]

export HOME="${TMP}/standalone"
prepare_sources
mkdir -p "${HOME}/.claude/projects/test" "${HOME}/legacy-codex/sessions" "${HOME}/.config"
ln -s "${HOME}/legacy-codex" "${HOME}/.codex"
printf local-claude-session > "${HOME}/.claude/projects/test/session.jsonl"
printf local-claude-config > "${HOME}/.claude/settings.json"
printf local-codex-session > "${HOME}/.codex/sessions/test.jsonl"
printf unrelated-config > "${HOME}/.config/sentinel"
if bash "${ROOT}/link.sh" --agents-only; then
  echo "既存エージェント設定の適用保留が報告されませんでした" >&2
  exit 1
fi
[ ! -L "${HOME}/.claude" ]
[ "${HOME}/.codex" -ef "${HOME}/legacy-codex" ]
[ "$(cat "${HOME}/.claude/projects/test/session.jsonl")" = local-claude-session ]
[ "$(cat "${HOME}/.claude/settings.json")" = local-claude-config ]
[ "$(cat "${HOME}/.codex/sessions/test.jsonl")" = local-codex-session ]
[ "$(cat "${HOME}/.config/sentinel")" = unrelated-config ]
[ ! -e "${HOME}/backup" ]

export HOME="${TMP}/legacy"
prepare_sources
ln -s dotfiles/.codex "${HOME}/.codex"
printf synthetic-legacy-session > "${HOME}/.codex/session"
bash "${ROOT}/link.sh" --agents-only
[ "$(readlink "${HOME}/.codex")" = dotfiles/.codex ]
[ "$(cat "${HOME}/.codex/session")" = synthetic-legacy-session ]
[ "${HOME}/.claude/settings.json" -ef "${HOME}/dotfiles/.claude/settings.json" ]
[ ! -e "${HOME}/.config" ]
[ ! -e "${HOME}/backup" ]

echo "link.sh テスト完了"
