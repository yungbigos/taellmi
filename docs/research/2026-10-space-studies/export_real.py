"""Step 1 of the space view (ADR 0017): your own concepts for the studies, on this Mac only.

Reads tällmi's local index read-only and writes the structure the studies need to --out: concept names and
kinds, their thoughts' dates, links and constellations. No thought text leaves the database. It prints an
anonymous summary (counts and sizes, no names) that is safe to share.

Run it through scripts/space-check.sh, which puts the output in a temporary folder and deletes it afterwards."""
import argparse, datetime, json, pathlib, sqlite3, statistics, sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))     # python3 -I leaves out the script's own folder
from space_graph import build  # noqa: E402

DEFAULT_DB = pathlib.Path.home() / 'Library/Containers/app.taellmi/Data/Library/Application Support/taellmi/taellmi.sqlite'

ap = argparse.ArgumentParser()
ap.add_argument('--db', type=pathlib.Path, default=DEFAULT_DB)
ap.add_argument('--out', type=pathlib.Path, required=True)
ap.add_argument('--min-thoughts', type=int, default=1, help='leave out concepts with fewer thoughts (default: keep all)')
args = ap.parse_args()

if not args.db.exists():
    sys.exit(f"no tällmi database at {args.db}. Is tällmi installed and has it found concepts yet?")
try:
    db = sqlite3.connect(args.db.resolve().as_uri() + '?mode=ro', uri=True)     # encoded, so any path stays read-only
    kinds = [r[0] for r in db.execute("SELECT id FROM node_kind WHERE parent_id = 'concept' AND enabled")]
except sqlite3.DatabaseError as error:
    sys.exit(f"can't read tällmi's database ({error}). macOS may have refused: allow Terminal to access "
             "data from other apps (System Settings → Privacy & Security), then run this again.")
marks = ','.join('?' * len(kinds))
concepts = {cid: dict(kind=kind, name=name, forms=[name]) for cid, kind, name in
            db.execute(f"SELECT id, kind, label FROM node WHERE kind IN ({marks}) AND entry_id IS NULL", kinds)}
mentioned = {}
for tid, cid in db.execute(f"""SELECT DISTINCT f.entry_id, e.to_id FROM edge e JOIN node f ON f.id = e.from_id
                               JOIN node c ON c.id = e.to_id WHERE e.kind = 'mentions' AND c.kind IN ({marks})""", kinds):
    mentioned.setdefault(tid, []).append(cid)
def local(created):                                     # the index stores UTC; the page shows your local time
    utc = datetime.datetime.strptime(str(created)[:19], '%Y-%m-%d %H:%M:%S').replace(tzinfo=datetime.timezone.utc)
    return utc.astimezone().strftime('%Y-%m-%dT%H:%M')
thoughts = [dict(id=tid, d=local(created), c=sorted(mentioned.get(tid, [])))
            for tid, created in db.execute("SELECT id, created_at FROM entry ORDER BY created_at")]
thoughts.sort(key=lambda t: t['d'])
if not concepts or not thoughts:
    sys.exit("tällmi hasn't found any concepts yet (it needs Apple Intelligence turned on).")

with_concepts = sum(1 for t in thoughts if t['c'])
min_shared = 1 if with_concepts < 300 else 2      # a small archive links concepts that share a single thought
data = build(thoughts, concepts, about='Your own concepts, read from tällmi on this Mac. No thought text.',
             label='your concepts · this mac only', min_thoughts=args.min_thoughts, min_shared=min_shared)
if not data['nodes']:
    sys.exit('no concept comes up often enough yet' + (' (try a lower --min-thoughts)' if args.min_thoughts > 1 else '') + '.')
args.out.write_text(json.dumps(data, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')

# the anonymous summary: numbers only, safe to paste anywhere
nodes, counts = data['nodes'], sorted((n['n'] for n in data['nodes']), reverse=True)
def q(p):
    return counts[min(len(counts) - 1, int(len(counts) * p))]
by_kind = {k: sum(1 for n in nodes if n['kind'] == k) for k in kinds}
sizes = sorted((len(c['members']) for c in data['constellations']), reverse=True)
print(f"""
anonymous summary (no names; safe to share)
  thoughts:        {len(thoughts)} over {len(data['months'])} months, {sum(1 for t in thoughts if t['c'])} with concepts
  concepts:        {len(nodes)} ({', '.join(f'{k} {v}' for k, v in by_kind.items())})
  thoughts per concept: max {counts[0]}, top 10% {q(.1)}, median {statistics.median(counts):g}, \
only one thought {sum(1 for c in counts if c == 1)}
  concepts per thought: average {statistics.mean([len(t['c']) for t in thoughts if t['c']] or [0]):.1f}
  links:           {len(data['edges'])} (from {min_shared} shared thought{'s' if min_shared > 1 else ''} up)
  constellations:  {sum(1 for s in sizes if s > 1)}, sizes {[s for s in sizes if s > 1][:12]}, concepts on their own {sum(1 for s in sizes if s == 1)}
  longest name:    {max(len(n['name']) for n in nodes)} characters
""")
