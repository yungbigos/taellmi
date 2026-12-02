"""Builds data.json for the space studies from the synthetic journal (eval/synthetic-journal): the concepts in
concepts.txt found by whole-word match (like tällmi's mentions), then links, constellations and neighbours
through space_graph.py, the same code step 1 uses on your own concepts.

    python3 docs/research/2026-10-space-studies/build_data.py

Everything in it is invented. The thoughts' text is kept, so the studies can show cards and a reading panel."""
import glob, json, pathlib, re, sys

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here))                              # python3 -I leaves out the script's own folder
from space_graph import build  # noqa: E402

journal = here.parents[2] / 'eval' / 'synthetic-journal'
LETTER = r'[\wäöüßÄÖÜ]'

entries = [json.loads(l) for f in sorted(glob.glob(str(journal / 'parts' / '*.jsonl')))
           for l in open(f, encoding='utf-8') if l.strip()]
entries.sort(key=lambda e: e['date'])

concepts, patterns = {}, {}
for line in (here / 'concepts.txt').read_text(encoding='utf-8').splitlines():
    if not line.strip() or line.startswith('#'):
        continue
    kind, name, forms = line.split('|')
    forms = [f.strip() for f in forms.split(',')]
    cid = f'{kind}:{name.lower()}'
    concepts[cid] = dict(kind=kind, name=name, forms=forms)
    words = '|'.join(re.escape(f) for f in sorted(forms, key=len, reverse=True))
    patterns[cid] = re.compile(rf'(?<!{LETTER})({words})(?!{LETTER})', re.I)

thoughts = [dict(id=e['id'], d=e['date'][:16], t=e['text'], c=[cid for cid, rx in patterns.items() if rx.search(e['text'])])
            for e in entries if len(e['text'].split()) >= 4]
data = build(thoughts, concepts, about="Synthetic journal (Kai, invented): concepts found by whole-word match, like tällmi's mentions.",
             label='synthetic journal')
(here / 'data.json').write_text(json.dumps(data, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
print(f"{len(data['nodes'])} concepts, {len(data['edges'])} links, {len(data['thoughts'])} thoughts, "
      f"{len(data['constellations'])} constellations, {len(data['months'])} months")
