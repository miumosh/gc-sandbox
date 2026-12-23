#!/usr/bin/env python3
"""このディレクトリの md から summary.html を作る（md が正）。各資料の「結論」は常に表示し、「図：」の節も常に表示し、ほかの ## は折りたたむ。図は fig/*.svg を埋め込む。"""
import html, re
from pathlib import Path

HERE = Path(__file__).parent
TABS = [("overview", "全体", "README.md"), ("settings", "設定変更", "01-eus-to-non-eus-settings.md"),
        ("decision", "切り替えの判断", "02-eus-to-rhui-summary.md"), ("unpinned", "固定しない場合", "03-client-unpinned.md"),
        ("pinned", "固定する場合", "04-client-pinned.md"), ("metadata", "メタデータとモジュール", "05-yum-repo-metadata.md"),
        ("dual", "両方を配る構成", "06-dual-repo-verification.md")]
FILE2TAB = {f: t for t, _, f in TABS}

def link(m):
    label, url = m.groups()
    tab = FILE2TAB.get(url)
    if tab: return f'<a href="#{tab}">{dict((t, n) for t, n, _ in TABS)[tab]}</a>'
    return label if url == "summary.html" else f'<a href="{url}">{label}</a>'

def inline(s):
    codes = []
    def keep(m):
        codes.append(m.group(1)); return f"\0{len(codes)-1}\0"
    s = html.escape(re.sub(r"`([^`]+)`", keep, s), quote=False)
    s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", link, s)
    return re.sub(r"\0(\d+)\0", lambda m: f"<code>{html.escape(codes[int(m[1])])}</code>", s)

def blocks(lines):
    out, i = [], 0
    while i < len(lines):
        l = lines[i]
        if not l.strip(): i += 1
        elif l.startswith("```"):
            j = i + 1
            while not lines[j].startswith("```"): j += 1
            out.append("<pre tabindex=\"0\"><code>" + html.escape("\n".join(lines[i+1:j])) + "</code></pre>"); i = j + 1
        elif l.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append([c.strip() for c in lines[i].strip().strip("|").split("|")]); i += 1
            assert all(len(r) == len(rows[0]) for r in rows), rows[0]
            head = "".join(f"<th>{inline(c)}</th>" for c in rows[0])
            body = "".join("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>" for r in rows[2:])
            out.append(f'<div class="tw"><table><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table></div>')
        elif re.match(r"(- |\d+\. )", l):
            tag, pat = ("ul", r"- ") if l.startswith("- ") else ("ol", r"\d+\. ")
            items = []
            while i < len(lines) and re.match(pat, lines[i]):
                items.append("<li>" + inline(re.sub(pat, "", lines[i], count=1)) + "</li>"); i += 1
            out.append(f"<{tag}>{''.join(items)}</{tag}>")
        elif m := re.fullmatch(r"!\[(.+)\]\((.+\.svg)\)", l):
            out.append(f'<figure tabindex="0">{(HERE / m[2]).read_text(encoding="utf-8").strip()}</figure>'); i += 1
        elif l.startswith("> "): out.append(f'<p class="note">{inline(l[2:])}</p>'); i += 1
        else: out.append(f"<p>{inline(l)}</p>"); i += 1
    return "\n".join(out)

def panel(tab, name, file):
    text = (HERE / file).read_text(encoding="utf-8")
    parts, cur, fence = [["", []]], None, False
    for l in text.splitlines():
        if l.startswith("```"): fence = not fence
        if not fence and l.startswith("# "): title = l[2:]; continue
        if not fence and l.startswith("## "): parts.append([l[3:], []]); continue
        parts[-1][1].append(l)
    parts = [p for p in parts if p[0] != "資料の一覧"]
    body, n = [f"<h2>{inline(title)}</h2>"], 0
    intro = blocks(parts[0][1])
    if intro: body.append(f'<div class="intro">{intro}</div>')
    for h, ls in parts[1:]:
        if h == "結論": body.append(f'<section class="concl"><h3>結論</h3>{blocks(ls)}</section>')
        elif h.startswith("図："): body.append(f'<section class="figsec"><h3>{inline(h[2:])}</h3>{blocks(ls)}</section>')
        else:
            if not n: body.append('<div class="tools"><span>詳細（クリックで開く）</span><button type="button" data-all="1">すべて開く</button><button type="button" data-all="0">すべて閉じる</button></div>')
            n = 1
            body.append(f"<details><summary>{inline(h)}</summary><div class=\"body\">{blocks(ls)}</div></details>")
    body.append(f'<p class="src">元の資料：<a href="{file}">{file}</a></p>')
    return f'<section class="panel" role="tabpanel" id="p-{tab}" aria-labelledby="t-{tab}">' + "\n".join(body) + "</section>"

CSS = """
:root{--bg:#f6f7f8;--panel:#fff;--ink:#1c2126;--muted:#5b6570;--line:#d9dee3;--accent:#1f5fa8;--soft:#e9f0f8;--code:#eef1f4;color-scheme:light dark}
@media(prefers-color-scheme:dark){:root{--bg:#14171a;--panel:#1c2024;--ink:#e8ebee;--muted:#a3adb7;--line:#363d44;--accent:#8dbcf0;--soft:#222d39;--code:#282e34}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.75 "Hiragino Sans","Noto Sans JP","Yu Gothic UI",Meiryo,system-ui,sans-serif}
header,main{max-width:1080px;margin:0 auto;padding:0 16px}
h1{font-size:1.5rem;line-height:1.4;margin:28px 0 14px}h2{font-size:1.25rem;line-height:1.5;margin:0 0 10px}h3{font-size:1.02rem;margin:0 0 6px}
a{color:var(--accent)}
.tabs{position:sticky;top:0;z-index:2;display:flex;overflow-x:auto;background:var(--bg);border-bottom:1px solid var(--line)}
.tabs button{font:inherit;color:var(--muted);background:none;border:0;border-bottom:3px solid transparent;padding:10px 14px;white-space:nowrap;cursor:pointer}
.tabs button[aria-selected=true]{color:var(--ink);font-weight:600;border-color:var(--accent)}
:focus-visible{outline:2px solid var(--accent);outline-offset:-2px}
.panel{padding:22px 0 40px}.panel[hidden]{display:none}
.intro{color:var(--muted);font-size:.9rem}.intro ul{margin:0 0 14px;padding-left:1.3em}
.concl{background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:16px 18px}
.figsec{background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:16px 18px;margin-top:14px}
figure{margin:8px 0;overflow-x:auto}figure svg{display:block;width:100%;min-width:760px;height:auto}
.tools{display:flex;flex-wrap:wrap;align-items:center;gap:8px;margin:22px 0 8px}.tools span{font-weight:600;margin-right:auto}
.tools button{font:inherit;font-size:.85rem;color:var(--ink);background:var(--panel);border:1px solid var(--line);border-radius:6px;padding:3px 12px;cursor:pointer}
details{background:var(--panel);border:1px solid var(--line);border-radius:8px;margin:8px 0}
summary{cursor:pointer;padding:10px 16px;font-weight:600}details[open]>summary{border-bottom:1px solid var(--line)}
.body{padding:8px 18px 14px}p{margin:8px 0}li{margin:3px 0}
.tw{overflow-x:auto;margin:10px 0}table{border-collapse:collapse;width:100%;font-size:.9rem}
th,td{border-bottom:1px solid var(--line);padding:8px 10px;text-align:left;vertical-align:top;min-width:5.5em}th:first-child,td:first-child{min-width:2.4em}
th{background:var(--soft);white-space:nowrap}
code{font-family:ui-monospace,Menlo,Consolas,monospace;font-size:.88em;background:var(--code);padding:1px 4px;border-radius:4px;overflow-wrap:anywhere}
pre{background:var(--code);border-radius:6px;padding:12px 14px;overflow-x:auto;line-height:1.55;font-size:.86rem}pre code{background:none;padding:0;overflow-wrap:normal}
.note{background:var(--soft);border-radius:6px;padding:10px 14px}.src{color:var(--muted);font-size:.85rem;margin-top:18px}
@media print{.tabs,.tools{display:none}.panel[hidden]{display:block}}
"""
JS = """
(function(){
  var tabs=[].slice.call(document.querySelectorAll('[role=tab]'));
  function show(id,focus){
    var t=document.getElementById('t-'+id)||tabs[0];
    tabs.forEach(function(b){var on=b===t;b.setAttribute('aria-selected',on);b.tabIndex=on?0:-1;document.getElementById(b.getAttribute('aria-controls')).hidden=!on;});
    if(focus)t.focus();
    t.scrollIntoView({block:'nearest',inline:'nearest'});
  }
  function go(id,focus){history.replaceState(null,'','#'+id);show(id,focus);window.scrollTo(0,0);}
  tabs.forEach(function(b,i){
    b.addEventListener('click',function(){go(b.id.slice(2));});
    b.addEventListener('keydown',function(e){
      var n={ArrowRight:i+1,ArrowLeft:i-1,Home:0,End:tabs.length-1}[e.key];
      if(n===undefined)return;e.preventDefault();go(tabs[(n+tabs.length)%tabs.length].id.slice(2),true);});
  });
  window.addEventListener('hashchange',function(){show(location.hash.slice(1));window.scrollTo(0,0);});
  document.querySelectorAll('[data-all]').forEach(function(b){b.addEventListener('click',function(){
    b.closest('.panel').querySelectorAll('details').forEach(function(d){d.open=b.dataset.all==='1';});});});
  show(location.hash.slice(1));
})();
"""
nav = "".join(f'<button type="button" role="tab" id="t-{t}" aria-controls="p-{t}">{n}</button>' for t, n, _ in TABS)
doc = f"""<!doctype html>
<html lang="ja"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>RHEL 10 の非 EUS 化とローカルリポジトリ</title><style>{CSS}</style></head>
<body><header><h1>RHEL 10 の非 EUS 化とローカルリポジトリ</h1></header>
<main><div class="tabs" role="tablist" aria-label="大項目">{nav}</div>
{"".join(panel(*t) for t in TABS)}</main><script>{JS}</script></body></html>
"""
(HERE / "summary.html").write_text(doc, encoding="utf-8")
print("summary.html", len(doc))
