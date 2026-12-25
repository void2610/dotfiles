// 通知・ほかのセッション・webhook の文面にも依頼と同じ語が出るため、文面ではなく投入元で見分ける
const HUMAN_ORIGINS = new Set(["composer", "bridge", "sdk", "slack-ping"]);

export const isHumanPrompt = (originKind: string): boolean =>
  HUMAN_ORIGINS.has(originKind);
