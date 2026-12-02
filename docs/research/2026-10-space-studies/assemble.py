"""Builds the studies page: space.src.html with a data file inlined.
   space-studies.html is the page as published (no document skeleton); preview.html wraps it in one, for a
   local server. By default it uses data.json here; scripts/space-check.sh passes your own export instead.

    python3 docs/research/2026-10-space-studies/assemble.py [--data FILE] [--out FOLDER]"""
import argparse, pathlib

here = pathlib.Path(__file__).parent
ap = argparse.ArgumentParser()
ap.add_argument('--data', type=pathlib.Path, default=here / 'data.json')
ap.add_argument('--out', type=pathlib.Path, default=here)
args = ap.parse_args()

src = (here / 'space.src.html').read_text(encoding='utf-8')
page = src.replace('__DATA__', args.data.read_text(encoding='utf-8').replace('</', '<\\/'))
(args.out / 'space-studies.html').write_text(page, encoding='utf-8')
(args.out / 'preview.html').write_text(
    '<!doctype html><html><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">'
    '<style>[hidden]{display:none!important}body{margin:0}</style></head><body>' + page + '</body></html>',
    encoding='utf-8')
print(len(page))
