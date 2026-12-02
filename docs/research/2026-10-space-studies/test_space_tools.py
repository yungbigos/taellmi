"""Smoke test for the step 1 tooling: export_real.py against small stand-in databases with the app's tables.

    python3 -I docs/research/2026-10-space-studies/test_space_tools.py

Covers what a real archive can look like early on: links and constellations, no links at all, concepts that no
thought mentions, a database path with odd characters, times in the right time zone, and never any thought text."""
import datetime, json, pathlib, sqlite3, subprocess, sys, tempfile

here = pathlib.Path(__file__).parent
SECRET = 'THOUGHT-TEXT-MUST-NOT-LEAK'


def make_db(path, thoughts, concepts):
    """thoughts: [(id, 'YYYY-MM-DD HH:MM:SS', [concept ids])]; concepts: [(id, kind, label)]."""
    db = sqlite3.connect(path)
    db.executescript("""
        CREATE TABLE node_kind(id TEXT PRIMARY KEY, name TEXT, parent_id TEXT, system BOOLEAN, enabled BOOLEAN);
        CREATE TABLE entry(id TEXT PRIMARY KEY, created_at DATETIME, source TEXT, folder TEXT, text TEXT);
        CREATE TABLE node(id TEXT PRIMARY KEY, kind TEXT, entry_id TEXT, label TEXT, text TEXT);
        CREATE TABLE edge(id INTEGER PRIMARY KEY, kind TEXT, from_id TEXT, to_id TEXT, weight REAL);
        INSERT INTO node_kind VALUES ('concept','Concept',NULL,1,1),('person','Person','concept',0,1),
          ('place','Place','concept',0,1),('topic','Topic','concept',0,1),('emotion','Emotion','concept',0,1),
          ('fragment','Fragment',NULL,1,1);
    """)
    for cid, kind, label in concepts:
        db.execute("INSERT INTO node VALUES (?,?,NULL,?,NULL)", (cid, kind, label))
    for tid, created, cs in thoughts:
        db.execute("INSERT INTO entry VALUES (?,?,?,?,?)", (tid, created + '.000', 'spoken', tid, SECRET))
        db.execute("INSERT INTO node VALUES (?,?,?,NULL,?)", ('f-' + tid, 'fragment', tid, SECRET))
        for c in cs:
            db.execute("INSERT INTO edge(kind,from_id,to_id) VALUES ('mentions',?,?)", ('f-' + tid, c))
    db.commit()
    db.close()


def export(db, out):
    return subprocess.run([sys.executable, '-I', str(here / 'export_real.py'), '--db', str(db), '--out', str(out)],
                          capture_output=True, text=True)


CONCEPTS = [('concept:person:kim', 'person', 'Kim'), ('concept:place:hafen', 'place', 'Hafen'),
            ('concept:topic:garten', 'topic', 'Garten'), ('concept:emotion:ruhig', 'emotion', 'ruhig')]
failures = []
def check(name, ok, detail=''):
    print(('ok    ' if ok else 'FAIL  ') + name + (f' ({detail})' if detail and not ok else ''))
    if not ok:
        failures.append(name)


with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp)

    # an ordinary small archive, with a long empty stretch in it
    db = tmp / 'normal.sqlite'
    make_db(db, [('t1', '2019-03-14 23:30:00', ['concept:person:kim', 'concept:place:hafen']),
                 ('t2', '2025-11-02 08:00:00', ['concept:person:kim', 'concept:topic:garten']),
                 ('t3', '2025-11-20 19:15:00', ['concept:person:kim', 'concept:place:hafen', 'concept:emotion:ruhig'])],
            CONCEPTS)
    run = export(db, tmp / 'normal.json')
    check('exports an ordinary archive', run.returncode == 0, run.stderr)
    data = json.loads((tmp / 'normal.json').read_text())
    check('no thought text in the export', SECRET not in (tmp / 'normal.json').read_text())
    check('no thought text in the summary', SECRET not in run.stdout + run.stderr)
    check('no concept name in the summary', not any(name in run.stdout for _, _, name in CONCEPTS))
    local = datetime.datetime(2019, 3, 14, 23, 30, tzinfo=datetime.timezone.utc).astimezone().strftime('%Y-%m-%dT%H:%M')
    check('times are local, not UTC', data['thoughts'][0]['d'] == local, data['thoughts'][0]['d'])
    check('links come from shared thoughts', len(data['edges']) > 0)
    check('the months run from the first thought to the last', data['months'][0] <= '2019-03' and data['months'][-1] == '2025-11')

    # no links: every thought mentions one concept
    db = tmp / 'nolinks.sqlite'
    make_db(db, [('t1', '2025-11-01 10:00:00', ['concept:person:kim']), ('t2', '2025-11-03 10:00:00', ['concept:place:hafen'])], CONCEPTS)
    run = export(db, tmp / 'nolinks.json')
    data = json.loads((tmp / 'nolinks.json').read_text()) if run.returncode == 0 else {}
    check('exports an archive without links', run.returncode == 0 and data.get('edges') == [], run.stderr)
    check('without links, every concept is on its own', all(len(c['members']) == 1 for c in data.get('constellations', [])))
    if run.returncode == 0:
        out = tmp / 'nolinks-page'; out.mkdir()
        page = subprocess.run([sys.executable, '-I', str(here / 'assemble.py'), '--data', str(tmp / 'nolinks.json'), '--out', str(out)],
                              capture_output=True, text=True)
        check('builds the page without links', page.returncode == 0 and (out / 'preview.html').exists(), page.stderr)

    # concepts exist, but nothing mentions them
    db = tmp / 'unmentioned.sqlite'
    make_db(db, [('t1', '2025-11-01 10:00:00', [])], CONCEPTS)
    run = export(db, tmp / 'unmentioned.json')
    check('says so when no concept is mentioned', run.returncode != 0 and 'Traceback' not in run.stderr
          and not (tmp / 'unmentioned.json').exists(), run.stderr)

    # a path with characters that mean something in a URI stays read-only
    odd = tmp / 'odd?#%name'; odd.mkdir()
    db = odd / 'a?b#c.sqlite'
    make_db(db, [('t1', '2025-11-01 10:00:00', ['concept:person:kim', 'concept:place:hafen'])], CONCEPTS)
    before = sorted(p.name for p in odd.iterdir())
    run = export(db, tmp / 'odd.json')
    check('reads a database whose path has ? # %', run.returncode == 0, run.stderr)
    check('and creates no file next to it', sorted(p.name for p in odd.iterdir()) == before)

print('all passed' if not failures else f'{len(failures)} failed')
sys.exit(1 if failures else 0)
