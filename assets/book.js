"use strict";
const menu = document.querySelector("#menu-toggle");
menu.addEventListener("click", () => {
  const open = document.body.classList.toggle("nav-open");
  menu.setAttribute("aria-expanded", String(open));
});
document.querySelector("main").addEventListener("click", () => {
  document.body.classList.remove("nav-open"); menu.setAttribute("aria-expanded", "false");
});
document.querySelectorAll(".copy").forEach(button => button.addEventListener("click", async () => {
  const code = button.closest(".code-block").querySelector("code").textContent;
  try {
    let copied = false;
    if (navigator.clipboard && window.isSecureContext) {
      try { await navigator.clipboard.writeText(code); copied = true; } catch (_) { /* file:// permission fallback */ }
    }
    if (!copied) {
      const area = document.createElement("textarea"); area.value = code;
      area.style.position = "fixed"; area.style.opacity = "0"; document.body.append(area); area.select();
      const ok = document.execCommand("copy"); area.remove(); if (!ok) throw new Error("copy");
    }
    button.textContent = "복사됨";
  } catch (_) { button.textContent = "텍스트를 선택해 복사"; }
  setTimeout(() => { button.textContent = "복사"; }, 2000);
}));
const dialog = document.querySelector("#search-dialog");
const input = document.querySelector("#search-input");
document.querySelector("#search-open").addEventListener("click", () => { dialog.showModal(); input.focus(); });
document.querySelector("#search-close").addEventListener("click", () => dialog.close());
document.addEventListener("keydown", event => {
  if (event.key === "/" && !/INPUT|TEXTAREA|SELECT/.test(event.target.tagName) && !event.target.isContentEditable && !dialog.open) {
    event.preventDefault(); dialog.showModal(); input.focus();
  }
  if (event.key === "Escape") { document.body.classList.remove("nav-open"); menu.setAttribute("aria-expanded", "false"); }
});
input.addEventListener("input", () => {
  const query = input.value.trim().toLocaleLowerCase();
  const list = document.querySelector("#search-results"); list.replaceChildren();
  const status = document.querySelector("#search-status");
  if (query.length < 2) { status.textContent = "두 글자 이상 입력한다."; return; }
  const terms = query.split(/\s+/);
  const results = (window.BOOK_SEARCH || []).filter(page => terms.every(term => (page.title + " " + page.text).toLocaleLowerCase().includes(term)))
    .sort((a,b) => Number(b.title.toLocaleLowerCase().includes(query))-Number(a.title.toLocaleLowerCase().includes(query)));
  status.textContent = `${results.length}개 문서에서 찾았다.`;
  results.forEach(page => {
    const li = document.createElement("li"); const link = document.createElement("a");
    link.href = page.url; link.textContent = page.title; li.append(link);
    const at = page.text.toLocaleLowerCase().indexOf(terms[0]); const start = Math.max(0, at - 50);
    const excerpt = document.createElement("p"); excerpt.textContent = (start ? "… " : "") + page.text.slice(start, start + 200) + " …";
    li.append(excerpt); list.append(li);
  });
});
