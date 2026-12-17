// 解説ページの冒頭の「対象」に、PR の URL と見出しが入っているかを見る (対象が空のページを出した、2026-12-10)
const SOURCE_LINK =
  /<p class="source-link">[^<]*<a href="https:\/\/github\.com\/[^/"]+\/[^/"]+\/(pull\/\d+|commit\/[0-9a-f]{7,}|compare\/[^"]+|tree\/[^"]+)">[^<\s][^<]*<\/a>/;
export const explanationProblems = (html: string): string[] => {
  const problems: string[] = [];
  const left = [...new Set(html.match(/\{\{[A-Z_]+\}\}/g) ?? [])];
  if (left.length)
    problems.push(
      `テンプレートの差し込み口が埋まっていない: ${left.join(" ")}`,
    );
  if (!SOURCE_LINK.test(html))
    problems.push(
      '冒頭の <p class="source-link">対象: に、対象の PR (またはコミット・比較・ブランチ) の GitHub の URL と見出しの付いたリンクが無い',
    );
  return problems;
};
export const explanationDeny = (problems: string[]) =>
  `解説ページの対象が欠けている: ${problems.join("。")}。対象を入れてから書き直す・開くこと。`;
export const explanationMissing = (path: string) =>
  `開く解説ページ ${path} がまだ無い。ページを書くコマンドと開くコマンドを分け、書き終えてから開くこと (開く前に中身の対象を見るため)。`;
