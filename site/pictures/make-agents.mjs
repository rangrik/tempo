// Writes a made-up Tempo folder, so the site's pictures never show real work.
import { mkdirSync, writeFileSync } from "node:fs";

const folder = process.argv[2];
const ago = (minutes) => new Date(Date.now() - minutes * 60_000).toISOString();
const agents = [
  ["claude_code", "Spring launch", "Landing page", 6, "needs_permission", { reason: "question", text: "Which headline should go on the page, A or B?" }],
  ["codex", "Newsletter", "January issue", 2, "needs_permission", { reason: "permission", text: "Send the test email now?" }],
  ["chatgpt", "Customer survey", "Sum up the answers", 12, "turn_ended", { text: "Most people found us through a friend." }],
  ["claude_chat", "Spring launch", "Ad ideas", 4, "working", {}],
  ["codex", "Customer survey", "Clean up the spreadsheet", 9, "working", {}],
  ["claude_code", "Newsletter", "Subscriber page", 3, "working", {}],
];
const lines = agents.flatMap(([source, project, title, minutes, kind, rest], i) => {
  const same = { source, project, title, session: `made-up-${i}`, app: "com.example" };
  const start = { ...same, time: ago(minutes + 5), kind: "working", text: title };
  return kind === "working" ? [{ ...start, time: ago(minutes) }] : [start, { ...same, time: ago(minutes), kind, ...rest }];
});
mkdirSync(folder, { recursive: true });
writeFileSync(`${folder}/activity.jsonl`, lines.map((line) => JSON.stringify(line) + "\n").join(""));
