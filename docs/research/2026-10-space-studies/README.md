# Space studies (2026-10 to 2026-12)

Live 3D studies we used to decide what **space** (⌘4) becomes. The outcome is [ADR 0017](../../decisions/0017-the-space-view.md); the study called **space v2** is that decision as a picture.

The studies checked into the repo use invented data: the concepts come from the synthetic journal in `eval/synthetic-journal`, found by whole-word match the way tällmi's mentions work. [Step 1](#on-your-own-concepts-step-1) shows the same page on your own concepts, on your Mac only.

## Look at them

```bash
python3 docs/research/2026-10-space-studies/build_data.py
python3 docs/research/2026-10-space-studies/assemble.py
python3 -m http.server 8765 --bind 127.0.0.1 --directory docs/research/2026-10-space-studies
```

Then open `http://localhost:8765/preview.html`. The page loads three.js 0.160.0 from jsDelivr and the Funnel fonts from Google Fonts. It is a design tool and never part of the app.

- `build_data.py` writes `data.json`: 141 concepts, 670 links, 985 thoughts, 17 constellations. It and `export_real.py` build their data through `space_graph.py`.
- `assemble.py` inlines it into `space-studies.html` (the page as published) and `preview.html` (the same page with a document skeleton, for a local server). All three are generated and not checked in.
- For screenshots without a running animation, the page takes test parameters: `?pick=Lea,Sven&gt=4.5&theme=light&tick=240#v2` picks words, sets the timeline (months since the start), forces a theme and advances 240 frames. `?globe=1` steps inside a globe.

## The studies

| Group | Study | What it tried |
|---|---|---|
| agreed | **space v2** | the decision: neurons on globes, timeline, cards, path, hiding, keyboard |
| agreed | space v1 | the same, on the free word-cloud layout instead of globes |
| constellations | word cloud | a 3D word cloud; picked words open into thought cards |
| constellations | star chart | you stand inside; constellations as the sky, drawn by their strongest links |
| constellations | nebula | constellations as clouds of light, no lines until you point |
| constellations | globes | each constellation a sphere of words you can step into |
| brain | shell | constellations as lobes on a brain-shaped shell, links as fibres |
| brain | hemispheres | people and places on the left, topics and feelings on the right, joined by a bridge |
| brain | neurons | concepts as neurons whose branches reach toward their links; with the timeline |
| brain | growth | the year replayed on the shell |

## What we learned

- **One view, not a switcher.** Several looks multiply the work and weaken your sense of where things are.
- **Globes beat the free cloud for telling groups apart.** In the word cloud the constellations blur into each other; as globes, each group is a place.
- **Motion has to mean something.** Random signals and random branches read as decoration. In v2 branches point at real links and signals follow recent activity.
- **The timeline is most convincing when the structure grows too.** With full globes from the start, a replay only shows links appearing. Globes that are born, fill in and swell make the year visible.
- **Reading belongs next to the picture.** Cards with your own words around a picked word, plus the full list on the right, beat both "panel only" and "cards only".

## On your own concepts (step 1)

```bash
scripts/space-check.sh
```

It shows the studies on your own concepts, on this Mac only:

- It reads tällmi's local index read-only. macOS asks once whether Terminal may read tällmi's data.
- It writes **structure only** into a private temporary folder: concept names and kinds, each thought's date and the concepts it mentions, links and constellations. **No thought text.** Cards and the reading panel show which concepts each thought mentions instead of its words.
- It opens the page at `http://127.0.0.1:8766/preview.html#v2`. `serve_private.py` answers only requests for 127.0.0.1 and tells the browser to keep no copy. The page still loads three.js and the fonts from jsDelivr and Google Fonts; it sends them nothing.
- Ctrl-c stops it and deletes the folder.
- It prints an **anonymous summary** (counts and sizes, no names) that you can paste into a conversation or an issue.

- Times are shown in your local time zone. An empty stretch of more than two months folds into a short break on the timeline.

Options:
- `--db FILE` reads another copy of the database, for example the demo app's.
- `--min-thoughts 2` leaves out concepts with only one thought. Use it if a very large archive (well over a thousand concepts) makes the page slow to open.

`python3 -I docs/research/2026-10-space-studies/test_space_tools.py` checks the export against small stand-in databases: an ordinary archive, one without links, one where nothing is mentioned, a database path with odd characters, local times, and no thought text anywhere.
