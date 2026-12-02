"""Turns thoughts and the concepts they mention into the studies' data: monthly counts, links from shared
thoughts, constellations and neighbours. Shared by build_data.py (the invented journal) and export_real.py
(your own index, step 1 of ADR 0017), so both pages are built the same way."""
import collections, math, random


def build(thoughts, concepts, about, label, keep_per_concept=8, min_strength=.06, min_thoughts=3, min_shared=2):
    """thoughts: [{'id', 'd': 'YYYY-MM-DDTHH:MM', 'c': [concept ids], optional 't': text}], oldest first.
    concepts: {id: {'kind', 'name', 'forms'}}. Returns the dict the studies page reads as data.json."""
    first = (int(thoughts[0]['d'][:4]), int(thoughts[0]['d'][5:7]))

    def month(d):
        return (int(d[:4]) - first[0]) * 12 + int(d[5:7]) - first[1]
    span = month(thoughts[-1]['d']) + 1

    mentions = collections.defaultdict(list)
    for k, t in enumerate(thoughts):
        for cid in t['c']:
            mentions[cid].append(k)
    nodes = []
    for cid, c in concepts.items():
        ts = mentions[cid]
        if len(ts) < min_thoughts:
            continue
        hist = [0] * span
        for k in ts:
            hist[month(thoughts[k]['d'])] += 1
        nodes.append(dict(id=cid, kind=c['kind'], name=c['name'], n=len(ts), forms=c['forms'], h=hist,
                          first=thoughts[ts[0]]['d'][:10], last=thoughts[ts[-1]]['d'][:10]))
    kept = {n['id'] for n in nodes}
    for t in thoughts:
        t['c'] = [c for c in t['c'] if c in kept]

    # links: shared thoughts, strength relative to how often each concept comes up (Salton)
    count = {n['id']: n['n'] for n in nodes}
    pairs = collections.Counter()
    for t in thoughts:
        cs = sorted(t['c'])
        for a in range(len(cs)):
            for b in range(a + 1, len(cs)):
                pairs[(cs[a], cs[b])] += 1
    links = [dict(a=a, b=b, w=w, s=w / math.sqrt(count[a] * count[b])) for (a, b), w in pairs.items() if w >= min_shared]
    by_concept = collections.defaultdict(list)
    for l in links:
        by_concept[l['a']].append(l)
        by_concept[l['b']].append(l)
    strongest = {(l['a'], l['b']) for ls in by_concept.values() for l in sorted(ls, key=lambda l: -l['s'])[:keep_per_concept]}
    links = [l for l in links if (l['a'], l['b']) in strongest and l['s'] >= min_strength]

    # constellations: one level of Louvain on the link strengths
    random.seed(7)
    adj = collections.defaultdict(dict)
    for l in links:
        adj[l['a']][l['b']] = adj[l['b']][l['a']] = l['s']
    ids = [n['id'] for n in nodes]
    degree = {i: sum(adj[i].values()) for i in ids}
    total = sum(degree.values())
    group = {i: i for i in ids}
    weight = collections.Counter(degree)
    for _ in range(20):
        moved = False
        order = ids[:]
        random.shuffle(order)
        for i in order:
            own = group[i]
            weight[own] -= degree[i]
            near = collections.Counter()
            for j, s in adj[i].items():
                near[group[j]] += s
            best, gain = own, near[own] - weight[own] * degree[i] / total if total else 0
            for g, s in near.items():
                g_gain = s - weight[g] * degree[i] / total
                if g_gain > gain + 1e-9:
                    best, gain = g, g_gain
            group[i] = best
            weight[best] += degree[i]
            moved |= best != own
        if not moved:
            break
    groups = collections.defaultdict(list)
    for i in ids:
        groups[group[i]].append(i)
    name_of = {n['id']: n['name'] for n in nodes}
    constellations = []
    for k, members in enumerate(sorted(groups.values(), key=lambda g: -sum(count[i] for i in g))):
        members.sort(key=lambda i: -(sum(adj[i].get(j, 0) for j in members) * math.log(1 + count[i])))
        for i in members:
            group[i] = k
        constellations.append(dict(id=k, members=members, name=' · '.join(name_of[i] for i in members[:3])))
    for n in nodes:
        n['g'] = group[n['id']]

    # neighbours for "appears with" and the path: everything sharing at least two thoughts, strongest first
    index = {n['id']: k for k, n in enumerate(nodes)}
    neighbours = collections.defaultdict(list)
    for (a, b), w in pairs.items():
        if w >= min_shared:
            s = w / math.sqrt(count[a] * count[b])
            neighbours[a].append((b, w, s))
            neighbours[b].append((a, w, s))
    for n in nodes:
        n['nb'] = [[index[b], w] for b, w, s in sorted(neighbours[n['id']], key=lambda x: -x[2])[:30]]
    for c in constellations:
        c['members'] = [index[i] for i in c['members']]
    for t in thoughts:
        t['c'] = [index[c] for c in t['c']]

    months = [f'{first[0] + (first[1] - 1 + m) // 12}-{(first[1] - 1 + m) % 12 + 1:02d}' for m in range(span)]
    return dict(about=about, label=label, nodes=nodes,
                edges=[[index[l['a']], index[l['b']], l['w'], round(l['s'], 4)] for l in links],
                constellations=constellations, thoughts=thoughts, months=months)
