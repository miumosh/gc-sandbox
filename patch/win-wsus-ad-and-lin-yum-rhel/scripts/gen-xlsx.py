#!/usr/bin/env python3
"""patch-settings-checks.md と patching.md の表から、同じ内容の Excel を作る。

  使い方: python3 scripts/gen-xlsx.py   （patch/win-wsus-ad-and-lin-yum-rhel で実行）
  md を正とする。md を直したら、このスクリプトを実行し直して Excel を作り直す。
  - ## 見出しごとに 1 シート。表の下の箇条書きは「注意」として表の下に入れる
  - 表の右に、記入用の列（実施日・結果・備考など）を足す
  - <!-- --> でコメントアウトした行は、灰色の「実施しない（メモ）」の行として入れる
"""
import re
from pathlib import Path
from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.worksheet.datavalidation import DataValidation

BASE = Path(__file__).resolve().parent.parent
THIN = Side(style="thin", color="BFBFBF")
BORDER = Border(left=THIN, right=THIN, top=THIN, bottom=THIN)
HEAD_FILL = PatternFill("solid", fgColor="DCE6F8")
MEMO_FILL = PatternFill("solid", fgColor="EDEDED")
WRAP = Alignment(wrap_text=True, vertical="top")


# 「（〜だけ）」で始まる作業は、その VM の行だけを作る
ONLY = {"（RHEL 10.2 だけ）": "ptc-cli-rhel102", "（ptc-ad だけ）": "ptc-ad"}


def clean(cell: str) -> str:
    cell = cell.strip().replace("\\|", "|")
    cell = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", cell)  # リンクは文字だけ
    return cell.replace("`", "").replace("**", "")


def split_row(line: str) -> list[str]:
    body = line.strip()[1:-1].replace("\\|", "\0")
    return [clean(c.replace("\0", "\\|")) for c in body.split("|")]


def parse(md: Path):
    """[(見出し, 説明の段落, ヘッダ, 行[(cells, memo?)], 注意の箇条書き)]"""
    sections, cur, in_comment, in_code = [], None, False, False
    for line in md.read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            cur = {"title": line[3:].strip(), "lead": [], "head": None, "rows": [], "notes": []}
            sections.append(cur)
            continue
        if cur is None:
            continue
        if line.startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            (cur["lead"] if cur["head"] is None else cur["notes"]).append(line)
            continue
        if line.startswith("<!--"):
            in_comment = True
            continue
        if line.startswith("-->"):
            in_comment = False
            continue
        if in_comment:
            if line.startswith("|"):
                cur["rows"].append((split_row(line), True))
            elif line.strip():
                cur["notes"].append(clean(line.strip()))
            continue
        if line.startswith("|"):
            cells = split_row(line)
            if cur["head"] is None:
                cur["head"] = cells
            elif not all(re.fullmatch(r":?-+:?", c) for c in cells):
                cur["rows"].append((cells, False))
        elif line.startswith("- ") and cur["head"] is not None:
            cur["notes"].append(clean(line[2:]))
        elif line.strip() and not line.startswith("#"):
            (cur["lead"] if cur["head"] is None else cur["notes"]).append(clean(line.lstrip("> ")))
    for s in sections:  # コメント行は ID 順の位置に入れ直す
        s["rows"].sort(key=lambda r: [int(x) if x.isdigit() else x for x in re.split(r"(\d+)", r[0][0])])
    return [s for s in sections if s["head"]]


def write_sheet(ws, sec, extra_cols, widths, memo_label, vms=()):
    ws.append([sec["title"]])
    ws["A1"].font = Font(bold=True, size=13)
    for t in sec["lead"]:
        ws.append([t])
    ws.append([])
    head = sec["head"] + extra_cols
    ws.append(head)
    hr = ws.max_row
    for c in ws[hr]:
        c.font, c.fill, c.border, c.alignment = Font(bold=True), HEAD_FILL, BORDER, WRAP
    status_col = len(sec["head"]) + extra_cols.index("結果") + 1 if "結果" in extra_cols else None
    vm_col = len(sec["head"]) + extra_cols.index("対象VM") if "対象VM" in extra_cols else None
    for cells, memo in sec["rows"]:
        only = next((v for k, v in ONLY.items() if cells[1].startswith(k)), None)
        targets = [v for v in vms if only in (None, v)] or [""]
        for vm in targets:
            row = cells + [""] * len(extra_cols)
            if vm_col is not None:
                row[vm_col] = vm
            if memo and "結果" in extra_cols:
                row[status_col - 1] = memo_label
            ws.append(row)
            for c in ws[ws.max_row]:
                c.border, c.alignment = BORDER, WRAP
                if memo:
                    c.fill, c.font = MEMO_FILL, Font(color="7F7F7F", italic=True)
    last = ws.max_row
    if status_col and last > hr:
        dv = DataValidation(type="list", formula1='"OK,NG,保留,対象外,実施しない（メモ）"', allow_blank=True)
        ws.add_data_validation(dv)
        col = ws.cell(row=hr, column=status_col).column_letter
        dv.add(f"{col}{hr + 1}:{col}{last}")
    if sec["notes"]:
        ws.append([])
        ws.append(["注意"])
        ws.cell(row=ws.max_row, column=1).font = Font(bold=True)
        for n in sec["notes"]:
            ws.append(["・" + n])
    for i, w in enumerate(widths + [14] * len(extra_cols), start=1):
        ws.column_dimensions[ws.cell(row=hr, column=i).column_letter].width = w
    ws.freeze_panes = ws.cell(row=hr + 1, column=1)
    ws.auto_filter.ref = f"A{hr}:{ws.cell(row=hr, column=len(head)).column_letter}{last}"


def build(md_name, xlsx_name, sheet_names, extra_cols, widths_for, vms_for):
    secs = parse(BASE / md_name)
    wb = Workbook()
    wb.remove(wb.active)
    for sec in secs:
        name = next((v for k, v in sheet_names.items() if sec["title"].startswith(k)), sec["title"][:31])
        ws = wb.create_sheet(name)
        cols = [] if name == "概要" else extra_cols
        write_sheet(ws, sec, cols, widths_for(len(sec["head"])), "実施しない（メモ）", vms_for.get(name, ()))
    wb.save(BASE / xlsx_name)
    print(f"{xlsx_name}: " + ", ".join(f"{ws.title}({ws.max_row}行)" for ws in wb.worksheets))


build("patch-settings-checks.md", "patch-settings-checks.xlsx",
      {"1.": "Yumサーバ", "2.": "Yumクライアント", "3.": "WSUSサーバ", "4.": "Windowsクライアント"},
      ["対象VM", "実施日", "実施者", "結果", "備考"],
      lambda n: [8, 34, 70, 40][:n] if n == 4 else [20] * n,
      {"Yumサーバ": ["ptc-yum"], "Yumクライアント": ["ptc-cli-rhel8", "ptc-cli-rhel102"],
       "WSUSサーバ": ["ptc-wsus"], "Windowsクライアント": ["ptc-win", "ptc-ad"]})
build("patching.md", "patching.xlsx",
      {"0.": "概要", "1.": "ptc-yum", "2.": "ptc-cli-rhel8・rhel102", "3.": "ptc-wsus", "4.": "ptc-win・ptc-ad"},
      ["対象VM", "実施日時", "実施者", "結果", "備考"],
      lambda n: [7, 26, 70, 40][:n] if n == 4 else [6, 30, 50, 50][:n],
      {"ptc-yum": ["ptc-yum"], "ptc-cli-rhel8・rhel102": ["ptc-cli-rhel8", "ptc-cli-rhel102"],
       "ptc-wsus": ["ptc-wsus"], "ptc-win・ptc-ad": ["ptc-win", "ptc-ad"]})
