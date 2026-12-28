// A small Tempo to press, in place of the picture. Its rules and words are the app's own; its agents are made up.
{
  const agents = [
    { place: "Spring launch", task: "Landing page", tool: "Claude Code", time: "6m", state: "needs", says: "Which headline should go on the page, A or B?", answers: ["Go with A", "Go with B"] },
    { place: "Newsletter", task: "January issue", tool: "Codex", time: "2m", state: "needs", says: "Send the test email now?", answers: ["Yes, send it", "Wait for me"] },
    { place: "Customer survey", task: "Sum up the answers", tool: "ChatGPT", time: "12m", state: "done", says: "Most people found us through a friend.", answers: ["Good to know"] },
    { place: "Newsletter", task: "Subscriber page", tool: "Claude Code", time: "3m", state: "working" },
    { place: "Spring launch", task: "Ad ideas", tool: "Claude", time: "4m", state: "working" },
    { place: "Customer survey", task: "Clean up the spreadsheet", tool: "Codex", time: "9m", state: "working" },
  ];
  const signs = { needs: "M8 4.9v3.4M8 11v.2", done: "M5.3 8.2l1.9 1.9L10.8 6", working: "M8 4.9V8l2.2 1.5" };
  const demo = document.getElementById("demo"), bots = document.getElementById("bots");
  const isStill = matchMedia("(prefers-reduced-motion: reduce)");
  let all, muted, isOpen, list, chat, isTouched;
  const reset = () => { all = agents.map((a, id) => ({ ...a, id })); muted = new Set(); isOpen = true; list = chat = null; isTouched = false; };

  const mark = (state) => `<svg class="mark ${state}" viewBox="2 2 12 12"><circle cx="8" cy="8" r="5.5"/><path d="${signs[state]}"/></svg>`;
  const button = (act, words, kind = "") => `<button data-act="${act}" class="${kind}">${words}</button>`;
  const row = (a) => button(`chat ${a.id}`, `${mark(a.state === "earlier" ? "done" : a.state)}<span>${a.says && a.state !== "working"
    ? `<small>${a.place} · ${a.task}<i>${a.time}</i></small><strong>${a.says}</strong>` : `${a.task}<small>${a.place} · ${a.tool}<i>${a.time}</i></small>`}</span>`, `row ${a.state}`);

  const draw = () => {
    const shown = all.filter((a) => !muted.has(a.place)), of = (state) => shown.filter((a) => a.state === state);
    const needs = of("needs"), done = of("done"), working = of("working"), [first, ...others] = needs;
    const count = [needs.length && `${needs.length} ${needs.length > 1 ? "need" : "needs"} you`, done.length && `${done.length} done`].filter(Boolean).join(" · ");
    const badge = needs.length ? `<b class="badge">${needs.length}</b>` : mark(done.length ? "done" : "working").replace('"mark', '"badge mark');
    const lists = {
      Working: [working.length, () => working.map(row)],
      Earlier: [of("earlier").length, () => of("earlier").map(row)],
      "Put off": [of("later").length, () => of("later").map((a) => `<div class="project"><span>${a.task}<small>Back in 2h</small></span>${button(`back ${a.id}`, "Bring back")}</div>`)],
      Projects: [muted.size, () => ["Customer survey", "Newsletter", "Spring launch"].map((name) => {
        const waiting = all.filter((a) => a.place === name && a.state === "needs").length;
        return `<div class="project ${muted.has(name) ? "muted" : ""}"><span>${name}${muted.has(name) ? `<small>Muted${waiting ? ` · ${waiting} needs you` : ""}</small>` : ""}</span>${button(`mute ${name}`, muted.has(name) ? "Unmute" : "Mute")}</div>`;
      })],
    };
    const rail = `<div class="rail"><div class="top">${badge}<b>Tempo</b><span>${count || `${working.length} working`}</span>
        <a href="#find" class="round find" aria-label="See Find"><svg viewBox="0 0 16 16"><path d="M10 10l3 3"/><circle cx="7" cy="7" r="4"/></svg></a><button data-act="fold" class="round" aria-label="Collapse to a pill"><svg viewBox="0 0 16 16"><path d="M4 8h8"/></svg></button></div>
      ${first ? `<div class="card"><small>${first.place} · ${first.task}<i>${first.time}</i></small><strong>${first.says}</strong><p>${first.tool}</p>${button(`chat ${first.id}`, "Open", "dark")}${button(`later ${first.id}`, "Not now")}</div>` : ""}
      ${[...others, ...done].map(row).join("")}
      <div class="words">${Object.entries(lists).filter(([name, [n]]) => n || name === "Projects").map(([name, [n]]) =>
        `<button data-act="list ${name}" aria-expanded="${list === name}">${name === "Projects" && n ? "Muted" : name}${n ? ` <i>${n}</i>` : ""}</button>`).join("")}</div>
      ${lists[list] && (lists[list][0] || list === "Projects") ? lists[list][1]().join("") : ""}</div>`;
    const news = first ?? done[0];
    const pill = `<button class="pill ${first ? "" : "calm"}" data-act="unfold">${badge}<span>${news ? `<small>${news.place} · ${news.task}<i>${news.time}</i></small><strong>${news.says}</strong>` : `<small>${working.length} working</small><strong>Nothing needs you</strong>`}</span></button>`;
    const window = chat && `<div class="chat" role="group" aria-label="${chat.task}"><b>${chat.tool}</b><p>${chat.says ?? "Still on it. I'll tell you when I'm done."}</p><div>${(chat.state === "working" ? ["OK"] : chat.answers).map((words) => button("answer", words)).join("")}</div></div>`;
    demo.innerHTML = `${isOpen ? rail : pill}${window ?? ""}<p class="hint">${isTouched ? button("reset", count ? "Start over" : "All caught up. Start over") : "This one works. Go on, press something."}</p>`;
    all.forEach((a, i) => {
      const state = { earlier: "done", later: "needs" }[a.state] ?? a.state, figure = bots.children[i];
      const kind = `${state}${muted.has(a.place) || a.state === "later" ? " away" : ""}`;
      if (figure.className === kind) return;
      figure.className = kind;
      figure.src = `art/helper-${state}.webp`;
      // A small jump shows which helper the press was about.
      if (!isStill.matches) figure.animate({ transform: ["none", "translateY(-18px)", "none"] }, { duration: 380, easing: "ease-out" });
    });
  };

  demo.addEventListener("click", ({ target }) => {
    const act = target.closest("[data-act]")?.dataset.act;
    if (!act) return;
    const [verb, ...rest] = act.split(" "), what = rest.join(" "), one = all[what];
    isTouched = true;
    if (verb === "chat") chat = one;
    if (verb === "answer") {
      // An answered agent goes back to work, and a result that was read is old news.
      if (chat.state !== "working") { chat.state = chat.state === "needs" ? "working" : "earlier"; chat.time = "now"; }
      chat = null;
    }
    if (verb === "later") one.state = "later";
    if (verb === "back") one.state = "needs";
    if (verb === "mute") muted.has(what) ? muted.delete(what) : muted.add(what);
    if (verb === "list") list = list === what ? null : what;
    if (verb === "fold" || verb === "unfold") isOpen = verb === "unfold";
    if (verb === "reset") reset();
    draw();
    // Drawing again drops the pressed button, so give the keyboard its place back.
    const next = chat ? ".chat button" : { fold: ".pill", unfold: ".round:last-child", list: `[data-act="${act}"]`, mute: `[data-act="${act}"]` }[verb] ?? "button";
    demo.querySelector(next)?.focus({ preventScroll: true });
  });
  reset();
  draw();
}
