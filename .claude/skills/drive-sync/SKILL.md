---
name: drive-sync
description: チームメンバーが Google Drive 共有フォルダに置いたゲーム素材を rclone で ~/Documents/rclone/<repo> へ一方向同期するスキル。トリガー「素材を最新にして」「Drive の素材を同期して」「Drive にある素材を見て」「drive sync」等のユーザー指示、または Drive 素材を参照する必要があるタスクの着手前。
---

# drive-sync

Google Drive 共有フォルダ → `~/Documents/rclone/<repo>` の**一方向**ミラー。rclone 操作はすべて `scripts/sync.sh` に集約されている。

## 絶対ルール

- rclone を直接呼ばない。必ず `sync.sh` を経由する (同期方向・除外・削除上限を固定するため)
- Drive へ書き込む操作 (`copy`/`sync` の逆向き、`delete`、`mkdir` 等) は行わない。remote は `drive.readonly` スコープで作成しているので、書き込みは失敗するのが正常
- `~/Documents/rclone/<repo>` 内のファイルは編集しない。次回の同期で上書き・削除される

## コマンド

`<repo>` は省略するとカレントの git リポジトリ名になる。

```bash
~/.claude/skills/drive-sync/scripts/sync.sh status [repo]  # 差分確認 (dry-run)
~/.claude/skills/drive-sync/scripts/sync.sh pull [repo]    # 同期 + md の埋め込み画像切り出し
~/.claude/skills/drive-sync/scripts/sync.sh diff [repo]    # 直前の pull で置き換わった版との差分 (md/csv は本文の diff)
~/.claude/skills/drive-sync/scripts/sync.sh ls [repo]      # Drive 側のファイル一覧
~/.claude/skills/drive-sync/scripts/sync.sh list           # 登録済みプロジェクト一覧
```

素材を参照するタスクでは、まず `status` を実行し、差分があれば `pull` してから読む。

「更新して差分を確認」と言われたら `pull` の後に `diff` を実行する。`pull` は置き換え・削除される前の版を `~/Documents/rclone/_backup/<repo>/<日時>/` に退避する (直近 10 世代)。Google ドキュメントは Drive API から最新版しか取れないので、旧版の本文はこの退避版にしか無い。

`status` / `pull` の末尾に出る「フォルダの補足」に、どのフォルダがゲーム用素材でどれが広報・参考資料かが書いてある。探索範囲はこれに従って決め、ゲーム実装のタスクでは広報・旧版フォルダを参照しない。

## 認証

- `gdrive` / `gdrive-upload` は自前の OAuth クライアント (GCP プロジェクト `rclone`、`mythic-inn-509914-a7`) を使う。rclone 組み込みの client_id は 2026 年中に廃止されるため戻さない
- このアプリは公開ステータスを「本番環境」にしてある。「テスト中」に戻すと refresh token が 7 日で失効し、毎週 reconnect が要る
- 本番公開にはブランディングのホームページ (`https://www.void2610.dev`) とプライバシーポリシー (`/privacy`) と承認済みドメイン `void2610.dev` が必須。空だと「アプリを公開」が押せない
- reconnect した後は、m1server の `~/.config/rclone/rclone.conf` へも同じ内容をコピーする

## 同期結果の読み方

- Google ドキュメントは `.md`、スプレッドシートは `.csv`、スライドは `.pdf` でエクスポートされる
- md の埋め込み画像は `<ドキュメント名>.images/imageN.png` に切り出され、本文の参照はそのパスに書き換わっている。画像の中身が必要なら Read で開く
- スプレッドシートの csv は**先頭シートのみ**。他のシートが必要ならユーザーに伝える
- psd / blend / 音声などはファイル名・サイズ以上の情報は得られない
