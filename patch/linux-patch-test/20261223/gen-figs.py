#!/usr/bin/env python3
"""資料の図（fig/*.svg）を作る。md からは画像として参照し、gen-html.py は HTML に直接埋め込む。"""
import html
from pathlib import Path
OUT = Path(__file__).parent / "fig"
CSS = """.fig{--b:#fff;--i:#1c2126;--m:#5b6570;--l:#b9c2cb;--z:#eef2f6;--a:#1f5fa8;--g:#1d7048;--gs:#e2f2e9;--r:#b02a22;--rs:#fae5e3;--o:#8a5200;--os:#faeed9;font-family:"Hiragino Sans","Noto Sans JP","Yu Gothic UI",Meiryo,sans-serif;background:var(--b)}
@media(prefers-color-scheme:dark){.fig{--b:#1c2024;--i:#e8ebee;--m:#a3adb7;--l:#4a545e;--z:#242a30;--a:#8dbcf0;--g:#74d2a0;--gs:#1c3428;--r:#ff938a;--rs:#3e2321;--o:#f0b860;--os:#3a2e1a}}
.fig text{fill:var(--i);font-size:14px}.fig .s{fill:var(--m);font-size:12.5px}.fig .h{font-weight:700;font-size:15px}.fig .c{font-family:ui-monospace,Menlo,Consolas,monospace;font-size:12.5px}
.fig .g{fill:var(--g);font-weight:700}.fig .r{fill:var(--r);font-weight:700}.fig .o{fill:var(--o);font-weight:700}
.fig .zone{fill:var(--z);stroke:var(--l)}.fig .box{fill:var(--b);stroke:var(--l)}.fig .ok{fill:var(--gs);stroke:var(--g)}.fig .ng{fill:var(--rs);stroke:var(--r)}.fig .wa{fill:var(--os);stroke:var(--o)}
.fig .ln{stroke:var(--a);stroke-width:2;fill:none}.fig .hd{fill:var(--a)}.fig .dn{stroke:var(--r);stroke-width:2;stroke-dasharray:5 4;fill:none}.fig .ax{stroke:var(--l)}"""
T = lambda x, y, s, c="", a="start": f'<text x="{x}" y="{y}" class="{c}" text-anchor="{a}">{html.escape(s)}</text>'
B = lambda x, y, w, h, c="box": f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" class="{c}"/>'
A = lambda x1, y, x2: f'<path d="M{x1} {y}H{x2-8}" class="ln"/><path d="M{x2} {y}l-10 -5v10z" class="hd"/>'
def save(name, w, h, label, parts):
    (OUT / f"{name}.svg").write_text(f'<svg xmlns="http://www.w3.org/2000/svg" class="fig" viewBox="0 0 {w} {h}" role="img" aria-label="{html.escape(label)}"><style>{CSS}</style>{"".join(parts)}</svg>\n', encoding="utf-8")

# 1. 全体の構成
p = [B(10, 40, 220, 400, "zone"), T(24, 66, "Google の RHUI", "h"), T(24, 86, "インターネット側", "s"),
     B(320, 40, 350, 400, "zone"), T(334, 66, "Yum サーバ（RHEL 8）", "h"), T(334, 86, "10.30.0.10　httpd で /repo を公開", "s"),
     B(750, 40, 240, 400, "zone"), T(764, 66, "クライアント", "h"), T(764, 86, "閉域。Yum サーバにだけ届く", "s")]
rows = [(105, "EUS 10.2", "10.2 の修正が続く", "eus/rhel10/rhui/10.2", "EUS 版の証明書で取得", "/repo/rhel10/eus/10.2/", "RHEL 10（EUS 版）", "releasever = 10.2", "10.2 のまま修正が届く", "g", "ok"),
        (215, "標準 10", "常に最新（今は 10.3）", "dist/rhel10/rhui/10", "標準版の証明書で取得", "/repo/rhel10/dist/10/", "RHEL 10（標準版）", "releasever なし", "10.3 に上がる", "o", "wa"),
        (325, "標準 8", "", "dist/rhel8/rhui/8", "Yum サーバ自身の証明書で取得", "/repo/RHEL8/", "RHEL 8.10", "", "8.10 の修正が届く", "g", "ok")]
for y, a, a2, u, c1, d, k, rel, res, rc, bc in rows:
    p += [B(24, y, 192, 95), T(36, y+26, a, "h"), T(36, y+48, a2 or "RHEL 8 用", "s"), T(36, y+74, u, "c"),
          A(218, y+48, 332), B(334, y, 322, 95), T(346, y+26, c1, "s"), T(346, y+58, d, "c"), T(346, y+80, "baseos／appstream", "s"),
          A(658, y+48, 762), B(764, y, 212, 95, bc), T(776, y+26, k, "h"), T(776, y+50, rel or "固定なし", "c" if rel else "s"), T(776, y+77, res, rc)]
p += [T(275, 143, "HTTPS", "s", "middle"), T(275, 178, "Cloud NAT", "s", "middle"), T(710, 143, "HTTP", "s", "middle"),
      '<path d="M870 440V478H120V440" class="dn"/>', T(495, 473, "✕ クライアントから RHUI へは直接届かない", "r", "middle")]
save("architecture", 1000, 495, "RHUI から Yum サーバが EUS と標準を別々に取得し、閉域のクライアントへ版ごとに配る構成", p)

# 2. 固定と参照先の関係
p = [T(20, 28, "クライアントの設定", "h"), T(390, 28, "実際に見に行く場所", "h"), T(700, 28, "結果（実機で確認）", "h")]
for i, (rel, base, real, res, sub, rc, bc) in enumerate([
    ("10.2", "eus/$releasever", "eus/10.2", "10.2 のパッチを受け取れる", "更新 32 件", "g", "ok"),
    ("10.2", "dist/$releasever", "dist/10.2（停止中）", "受け取れない", "0 件。エラーも出ない", "r", "ng"),
    ("10.2", "dist/10（直書き）", "dist/10", "固定が効かず 10.3 に上がる", "更新 215 件", "o", "wa"),
    ("なし", "dist/$releasever", "dist/10", "10.3 に上がる", "更新 215 件", "o", "wa"),
    ("なし", "eus/$releasever", "eus/10（存在しない）", "404 で dnf 全体が止まる", "", "r", "ng")]):
    y = 45 + i * 74
    p += [B(20, y, 290, 60), T(34, y+25, f"固定：{rel}"), T(34, y+47, f"baseurl：{base}", "c"), A(314, y+30, 386),
          B(390, y, 230, 60), T(404, y+36, real, "c"), A(624, y+30, 696), B(700, y, 280, 60, bc), T(714, y+(26 if sub else 36), res, rc)]
    if sub: p.append(T(714, y+47, sub, "s"))
save("pin-result", 1000, 420, "クライアントの固定と baseurl の組み合わせごとの結果", p)

# 3. 修正が届く期間（x: 2026-05 からの月数）
X = lambda m: 150 + m * 32
p = [f'<path d="M{X(m)} 50V265" class="ax"/>' + T(X(m), 40, s, "s", "middle") for m, s in [(0, "2026-05"), (6, "2026-11"), (12, "2027-05"), (18, "2027-11"), (24, "2028-05")]]
def bar(y, a, b, c, s, sc=""): return B(X(a), y, X(b)-X(a), 40, c) + T((X(a)+X(b))/2, y+26, s, sc, "middle")
p += [T(20, 92, "標準 10.2", "h"), bar(66, .6, 6.3, "ok", "修正が届く（約 6 か月）", "g"), bar(66, 6.3, 24, "ng", "新しい修正は出ない", "r"),
      T(20, 157, "標準 10.3", "h"), bar(131, 6.3, 12, "ok", "修正が届く", "g"), T(X(12)+10, 157, "10.4 が出るまで（2027-05 ごろ。推測）", "s"),
      T(20, 222, "EUS 10.2", "h"), bar(196, .6, 24, "ok", "10.2 のまま修正が届く（2028-05 まで）", "g"),
      f'<path d="M{X(7.7)} 50V275" class="dn"/>', T(X(7.7), 292, "検証日 2026-12-23", "r", "middle")]
save("support-timeline", 960, 305, "標準 10.2 は 2026 年 11 月で修正が止まり、EUS 10.2 は 2028 年 5 月まで続く", p)

# 4. リポジトリの構成とモジュール
p = []
for x, title, tree, url, res in [
    (10, "現在：親ディレクトリで createrepo_c", [("/repo/RHEL8/", 0, ""), ("repodata/", 1, "← まとめて 1 つ。modules なし"), ("rhui-…-appstream-rhui-rpms/", 1, ""), ("*.rpm", 2, ""), ("rhui-…-baseos-rhui-rpms/", 1, ""), ("*.rpm", 2, "")],
     "baseurl：…/RHEL8", [("通常のパッケージ：入る", "g"), ("モジュール：入らない", "r")]),
    (510, "変更後：--download-metadata", [("/repo/RHEL8/", 0, ""), ("rhui-…-appstream-rhui-rpms/", 1, ""), ("repodata/", 2, "← modules あり"), ("Packages/", 2, ""), ("rhui-…-baseos-rhui-rpms/", 1, ""), ("repodata/", 2, ""), ("Packages/", 2, "")],
     "baseurl：repo ごとに 1 つずつ（計 2 つ）", [("通常のパッケージ：入る", "g"), ("モジュール：入る", "g")])]:
    p += [B(x, 10, 480, 335, "zone"), T(x+16, 38, title, "h"), B(x+16, 52, 448, 182)]
    for i, (n, d, note) in enumerate(tree):
        p.append(T(x+30+d*26, 76+i*24, n, "c"))
        if note: p.append(T(x+30+d*26+95, 76+i*24, note, "g" if "あり" in note else "r"))
    p += [T(x+16, 260, url)]
    for i, (s, c) in enumerate(res): p += [B(x+16+i*228, 275, 220, 50, "ok" if c == "g" else "ng"), T(x+126+i*228, 305, s, c, "middle")]
save("repo-layout", 1000, 355, "現在の構成と変更後の構成のディレクトリとモジュールの違い", p)
print("fig/*.svg を作成")
