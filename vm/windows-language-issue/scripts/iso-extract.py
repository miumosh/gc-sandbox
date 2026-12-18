#!/usr/bin/env python3
"""ISO をマウントせずに、中のファイルを一覧・取り出す（インターネット側の Linux 端末用。T2-B）。

Microsoft の ISO は UDF 形式（ISO9660 の部分にはファイルがない）なので、UDF で読む。
  準備:  python3 -m venv venv && venv/bin/pip install pycdlib
  一覧:  venv/bin/python iso-extract.py <ISO> list [正規表現]
  取出:  venv/bin/python iso-extract.py <ISO> extract <正規表現> <出力先フォルダ>
  例:    venv/bin/python iso-extract.py lof.iso extract 'Notepad-FoD-Package.*ja-JP' ./out
"""
import os
import re
import sys

import pycdlib


def walk(iso, path="/"):
    for child in iso.list_children(udf_path=path):
        raw = child.file_identifier()
        # UDF のファイル名は 16 ビット（UTF-16BE）で入っていることがある（Microsoft の ISO はそう）
        name = raw.decode("utf-16-be") if b"\x00" in raw else raw.decode("utf-8", "replace")
        if name in (".", ".."):
            continue
        full = path.rstrip("/") + "/" + name
        if child.is_dir():
            yield from walk(iso, full)
        else:
            yield full, child.get_data_length()


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    iso_path, cmd = sys.argv[1], sys.argv[2]
    pattern = re.compile(sys.argv[3], re.I) if len(sys.argv) > 3 else None
    iso = pycdlib.PyCdlib()
    iso.open(iso_path)
    try:
        if not iso.has_udf():
            sys.exit("UDF がない ISO です")
        for path, size in walk(iso):
            if pattern and not pattern.search(path):
                continue
            if cmd == "list":
                print(f"{size:>12,}  {path}")
            elif cmd == "extract":
                out = os.path.join(sys.argv[4], os.path.basename(path))
                iso.get_file_from_iso(out, udf_path=path)
                print(f"extracted {path} -> {out} ({size:,} bytes)")
    finally:
        iso.close()


if __name__ == "__main__":
    main()
