// 直接 Play に入るとミュートも保存先の切り離しも掛からず、利用者のエディタを鳴らし本番のセーブを書き換える (Editor/Playmode/Enter なら両方掛かる)
const ULOOP_PLAY_RE = /\buloop\s+control-play-mode\b[\s\S]*--action\s+["']?Play\b/;
const DYNAMIC_CODE_RE = /\buloop\s+execute-dynamic-code\b/;
const ENTER_PLAY_IN_CODE_RE = /\bEnterPlaymode\s*\(|\bisPlaying\s*=\s*true\b/;

const REASON =
  "Play モードへの直接の切り替えをブロック: 確認のための Play は `liminal --mode editor exec Editor/Playmode/Enter` で入ること (音を消し、本番の保存先を切り離した Play になる)。抜けるときは `liminal --mode editor exec Editor/Playmode/Exit`。";

export function playModeDeny(cmd: string): string | undefined {
  if (ULOOP_PLAY_RE.test(cmd)) return REASON;
  if (DYNAMIC_CODE_RE.test(cmd) && ENTER_PLAY_IN_CODE_RE.test(cmd)) return REASON;
  return undefined;
}
