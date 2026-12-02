"""Builds the studies page: space.src.html with data.json inlined.
   space-studies.html is the page as published (no document skeleton);
   preview.html wraps it in one, for opening locally through a small web server."""
import pathlib

here = pathlib.Path(__file__).parent
src = (here / 'space.src.html').read_text(encoding='utf-8')
data = (here / 'data.json').read_text(encoding='utf-8').replace('</', '<\\/')
page = src.replace('__DATA__', data)
(here / 'space-studies.html').write_text(page, encoding='utf-8')
(here / 'preview.html').write_text(
    '<!doctype html><html><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">'
    '<style>[hidden]{display:none!important}body{margin:0}</style></head><body>' + page + '</body></html>',
    encoding='utf-8')
print(len(page))
