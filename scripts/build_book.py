"""Build the offline study book from its Markdown sources (no web server needed)."""
from __future__ import annotations

import argparse
import html
import json
import posixpath
import re
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit

import markdown
from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexers import get_lexer_by_name
from pygments.util import ClassNotFound

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "html"
SOURCES = [ROOT / "README.md", *sorted(ROOT.glob("[0-9][0-9]-*/README.md")),
           *(ROOT / "appendix" / f for f in ["glossary.md", "openbao-2.7.2-notes.md", "troubleshooting.md"]),
           ROOT / "docs/authoring.md", ROOT / "docs/verification.md"]


def slugify(value: str, separator: str) -> str:
    value = re.sub(r"<[^>]*>", "", value).strip().lower()
    value = re.sub(r"[^\w\-\s]", "", value, flags=re.UNICODE)
    return re.sub(r"\s", separator, value)


def destination(path: Path) -> str:
    rel = path.relative_to(ROOT)
    if rel == Path("README.md"):
        return "index.html"
    return (rel.parent.name if rel.name == "README.md" else f"{rel.parent.name}-{rel.stem}") + ".html"


def title(path: Path) -> str:
    return path.read_text(encoding="utf-8").splitlines()[0].lstrip("# ")


def rewrite_url(url: str, source: Path, targets: dict[Path, str]) -> str:
    parsed = urlsplit(html.unescape(url))
    if parsed.scheme or parsed.netloc or not parsed.path:
        return url
    target = (source.parent / unquote(parsed.path)).resolve()
    new = targets.get(target)
    if new is None:
        new = posixpath.relpath(target.as_posix(), OUTPUT.as_posix())
        new = quote(new, safe="/-._~")
    return new + ("?" + parsed.query if parsed.query else "") + ("#" + parsed.fragment if parsed.fragment else "")


def code_block(match: re.Match) -> str:
    lang = match[1] or "text"
    raw = html.unescape(match[2])
    labels = {
        "powershell": "PowerShell · 호스트에서 실행",
        "sh": "sh · 컨테이너 안에서 실행",
        "openbao-console": "OpenBao 웹 화면 · Console에서 한 줄씩 실행",
        "text": "출력 / 형식 예시",
    }
    try:
        inner = highlight(raw, get_lexer_by_name(lang), HtmlFormatter(nowrap=True))
    except ClassNotFound:
        inner = html.escape(raw)
    button = '<button class="copy" type="button" aria-label="코드 복사">복사</button>' if lang != "text" else ""
    return f'<div class="code-block"><div class="code-head"><span>{labels.get(lang, html.escape(lang))}</span>{button}</div><pre><code class="language-{lang}">{inner}</code></pre></div>'


def build() -> None:
    OUTPUT.mkdir(exist_ok=True)
    targets = {p.resolve(): destination(p) for p in SOURCES}
    titles = {p: title(p) for p in SOURCES}
    search = []
    for index, source in enumerate(SOURCES):
        md = markdown.Markdown(extensions=["extra", "toc", "sane_lists"],
                               extension_configs={"toc": {"slugify": slugify, "toc_depth": "2-3"}})
        raw = source.read_text(encoding="utf-8")
        render_source = re.sub(r"<details(\s+open)?>", lambda m: '<details markdown="1"' + (m[1] or '') + '>', raw)
        body = md.convert(render_source)
        body = re.sub(r'(href|src)="([^"]+)"', lambda m: f'{m[1]}="{rewrite_url(m[2], source, targets)}"', body)
        def enlarge_image(match):
            src = re.search(r'src="([^"]+)"', match[0])
            if not src:
                return match[0]
            concept = bool(re.search(r'/diagrams/ch[0-9]{2}-', src[1]))
            classes = 'figure-open concept-figure' if concept else 'figure-open'
            hint = '개념도 · 좁은 화면에서는 좌우로 넘겨 보기 · 원본 크기로 열기 ↗' if concept else '원본 크기로 보기 ↗'
            caption = ""
            if "/screenshots/" in src[1]:
                alt = re.search(r'\balt="([^"]+)"', match[0])
                if alt:
                    caption = f'<span class="screen-caption" aria-hidden="true">{alt[1]}</span>'
            return f'<a class="{classes}" href="{src[1]}" target="_blank" rel="noopener">{match[0]}{caption}<span>{hint}</span></a>'
        body = re.sub(r'<img\b[^>]*>', enlarge_image, body)
        body = re.sub(r'<pre><code(?: class="language-([\w+-]+)")?>(.*?)</code></pre>', code_block, body, flags=re.S)
        # Tables scroll within the page rather than widening the document on a phone.
        body = body.replace("<table>", '<div class="table-scroll" tabindex="0" role="region" aria-label="가로로 스크롤할 수 있는 표"><table>').replace("</table>", "</table></div>")
        nav = []
        for n, p in enumerate(SOURCES):
            if n in [1, 4, 7, 12, 15]:
                nav.append(f'<p class="nav-group">{ {1:"처음 시작하기",4:"앱에 전달하기",7:"연결과 운영",12:"찾아보기",15:"문서 관리"}[n]}</p>')
            active = ' aria-current="page"' if p == source else ""
            nav.append(f'<a href="{destination(p)}"{active}>{html.escape(titles[p])}</a>')
        previous = SOURCES[index - 1] if index else None
        following = SOURCES[index + 1] if index + 1 < len(SOURCES) else None
        pager = ''.join(f'<a class="{side}" href="{destination(p)}"><small>{label}</small>{html.escape(titles[p])}</a>'
                        for side, label, p in [("prev", "이전", previous), ("next", "다음", following)] if p)
        page = f'''<!doctype html>
<html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light"><title>{html.escape(titles[source])} | OpenBao 스터디</title>
<link rel="stylesheet" href="../assets/book.css"><script src="search-index.js" defer></script><script src="../assets/book.js" defer></script></head>
<body><a class="skip" href="#content">본문으로 건너뛰기</a>
<header class="topbar"><button id="menu-toggle" type="button" aria-expanded="false" aria-controls="book-nav">목차</button><a class="brand" href="index.html">OpenBao <span>스터디</span></a><span class="edition">2.7.2 실습 노트</span><button id="search-open" type="button">검색 <kbd>/</kbd></button></header>
<div class="book-layout"><nav id="book-nav" aria-label="책 전체 목차"><p class="book-caption">키 관리 서비스를 앱에 연결하기</p>{''.join(nav)}<a class="source-link" href="../README.md">Markdown 원문</a></nav>
<main id="content"><div class="reading-meta">개인 학습 프로젝트 · OpenBao 2.7.2 <a href="../{source.relative_to(ROOT).as_posix()}">이 장의 원문</a></div><article>{body}</article><nav class="pager" aria-label="장 이동">{pager}</nav><footer>명령은 표시된 실행 위치에서 한 단계씩 진행한다. 출력의 시각·해시·IP는 환경에 따라 달라질 수 있다.</footer></main>
<aside class="chapter-toc" aria-label="이 장의 목차"><p>이 장에서</p>{md.toc}</aside></div>
<dialog id="search-dialog" aria-labelledby="search-title"><div class="search-heading"><h2 id="search-title">책 전체에서 찾기</h2><button id="search-close" type="button" aria-label="검색 닫기">닫기</button></div><label for="search-input">명령, 용어, 오류 메시지</label><input id="search-input" type="search" autocomplete="off" placeholder="예: secret-id, 봉인, permission denied"><p id="search-status" role="status">두 글자 이상 입력한다.</p><ol id="search-results"></ol></dialog>
</body></html>'''
        (OUTPUT / destination(source)).write_text(page, encoding="utf-8", newline="\n")
        # Plain text makes search portable to file:// and avoids inserting source HTML.
        text = re.sub(r"<[^>]+>", " ", md.convert(raw))
        search.append({"title": titles[source], "url": destination(source), "text": re.sub(r"\s+", " ", html.unescape(text))})
    (OUTPUT / "search-index.js").write_text("window.BOOK_SEARCH=" + json.dumps(search, ensure_ascii=False) + ";\n", encoding="utf-8")
    print(f"Built {len(SOURCES)} pages in {OUTPUT}")


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links, self.ids = [], set()

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if "id" in attrs:
            self.ids.add(attrs["id"])
        for name in ("href", "src"):
            if name in attrs:
                self.links.append(attrs[name])


def check() -> None:
    errors = []
    pages = list(OUTPUT.glob("*.html"))
    parsed = {}
    for path in pages:
        parser = Links()
        parser.feed(path.read_text(encoding="utf-8"))
        parsed[path.resolve()] = parser
    for path, parser in parsed.items():
        for url in parser.links:
            bits = urlsplit(url)
            if bits.scheme or bits.netloc:
                continue
            target = (path.parent / unquote(bits.path)).resolve() if bits.path else path
            if not target.exists():
                errors.append(f"{path.name}: missing {url}")
            elif bits.fragment and target in parsed and unquote(bits.fragment) not in parsed[target].ids:
                errors.append(f"{path.name}: missing anchor {url}")
    if len(pages) != len(SOURCES):
        errors.append(f"Expected {len(SOURCES)} pages, got {len(pages)}")
    if errors:
        raise SystemExit("\n".join(errors))
    print(f"Checked {len(pages)} pages: local links, images, scripts and anchors OK")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check", action="store_true", help="Check generated links and anchors")
    args = cli.parse_args()
    build()
    if args.check:
        check()
