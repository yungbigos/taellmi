# 0017 — The space view: your concepts as globes in 3D

- **Status:** accepted (2026-12-02). Builds on ADR 0005 (typed graph), ADR 0006 (no slop) and ADR 0012 (concepts). Replaces RealityKit as the plan for space in [plan.md](../plan.md) section 5a.
- **Issues:** #43 (concepts overview), #5 (design prototypes), #6 (mind palace); the build steps are #60 to #67, listed at the end.
- **Studies:** [docs/research/2026-10-space-studies](../research/2026-10-space-studies/README.md). The study **space v2** is this decision as a picture.

## Decision

### What you see
- **One view, no switcher.** ⌘4 shows every person, place, topic and feeling as a word in 3D.
- **Constellations are globes.** Each group the graph finds is a sphere: its words sit on the surface and a dotted skin shows its outline. Each globe takes its own shade of the brand's blue, so neighbouring groups read apart. No new colours.
- **Words are neurons.** Each word has a small glowing body. Its branches reach toward the concepts it is linked to, further the more thoughts they share. Links inside a globe run through it; links between two globes run as one bundle per pair.
- **Zoom levels, no cap.** Far out you read the globes' names and the most-mentioned words; closer in, every word. No concept is ever dropped. What counts as most-mentioned is relative to your archive (its top 15%), so it works with a dozen thoughts or thousands. The thresholds are settings.
- **Names are computed.** A constellation's name is its three strongest words ("Lea · Isar · Flaucher"): no generated title, and no renaming in this version.
- **Click a globe's name to step inside it.** Its words surround you; esc brings you back out.
- **Scrolling zooms toward the cursor**, like a map: the point under the pointer stays under it, so you zoom into what you're looking at. Dragging turns the view around that spot; esc goes back to the overview.
- **Type follows the brand:** flat type on planes, sharp up close, blurred and faded far away. The view follows light and dark.
- **Kinds show in the type, not in colour** (checked on real data in step 1, 2026-12-02): people in Funnel Display 600, places in Funnel Sans 600, topics in Funnel Sans 400, feelings in Funnel Sans italic. Blue only marks what you pick or point at.

### Picking and reading
- **Click a word:** the reading panel shows all its thoughts, a bar per month and "appears with". Its **5 newest thoughts** also open as cards around the word, in your own words (never the generated summary), with the word underlined. Click a card to find it in the panel; double-click to open it in flow.
- **Shift-click two words:** the strongest path between them through the links, each step with how many thoughts the pair shares. A signal travels the path.
- **Thoughts are dots** between the concepts they mention. Hover for the date and the first words; click to read it in the panel.
- **Hide a concept** from its right-click menu, next to rename and merge. It leaves space and the concept lists; the underlines in your text stay. Hides are Curation in `curation.json`; a "hidden concepts" list in settings → general brings them back.

### Time
- **A timeline from your first thought to today.** Space opens at today and is not playing. Play replays the whole range in about 40 seconds (a setting).
- **Long empty stretches fold away.** A stretch of more than two months without thoughts becomes a short break: the slider marks it, a replay skips past it while the date runs on, space says how many months were empty, and the month bars fold it into one cell. The two months are a setting.
- **Replaying, the structure grows:** a globe is born with its first concept, its skin fills in dot by dot with every mention, and it swells to full size by today. A word appears on the day you first said it and grows with each mention. A link appears, glowing briefly, the first time two concepts share a thought, and each new thought fires between its concepts. Words you haven't said in a while fade (the threshold is a setting).
- **The cards and the panel follow the date.**

### Motion that means something
- **Signals follow activity:** when idle, signals fire more often on links that came up recently. A newly saved thought fires the links between its concepts once.
- **Light on resources:** drift and signals run only while the window is in front and visible. They pause when it is hidden, covered or minimised, and in Low Power Mode. Untouched for a minute, space stops drifting and only new thoughts fire.
- **Reduce Motion** turns off the drift and the signals, and moves become cuts instead of flights.

### Data
- **A link means two concepts came up in the same thought.** Its strength is the number of shared thoughts relative to how often each concept comes up. Each concept keeps its 8 strongest links (a setting). In a small archive (fewer than 300 thoughts with concepts) one shared thought makes a link; from then on it takes two. Links are stored as the seeded `co_occurs` edge kind, with the shared-thought count as evidence.
- **Constellations are found on the links** by community detection and stored as `cluster` nodes with `member_of` edges, recording the method like every derived row.
- **A background step after `understand`** computes links, constellations and positions at `.utility` and saves them, so space opens with ready data.
- **Stable positions.** Positions and constellations change only with **"rebuild space"** in settings → general, which says that the words move to new places. Between rebuilds, a new concept joins the constellation of the concept it shares the most thoughts with and settles on that globe. A concept without links floats on its own outside the globes until it gets some.
- Everything derived can be rebuilt from the Archive. Hides survive a rebuild because they live in `curation.json`.
- Every tunable number (zoom thresholds, replay length, the quiet and recency windows, links per concept, globe sizes) is a setting in the seed JSON.

### Rendering
- **Metal**, through a small renderer of our own in the Explore window: words as textured planes whose blur comes from a blurrier texture level the further they are behind the focus, thin lines for links, and point sprites for dots, skins and signals.
- Layout and community detection run in Swift, in memory (ADR 0005), never on the main actor.

### Accessibility
- **VoiceOver gets the concepts as a list** grouped by constellation. Return picks the focused concept; the left and right arrows walk its links, and the camera follows.

## Not in this version
- Generated titles for constellations, and renaming them.
- Links by meaning (passage vectors) as a second kind of link.
- Walking through rooms (#6). The sea of thoughts (#36) stays an idea.

## Build steps
Each step is one PR against main.

1. **Real-data check** (#60). A script you run yourself writes your structure (concept names and kinds, each thought's date and the concepts it mentions, links, constellations; no thought text) to a temporary folder outside the repo, shows it in a local, unpublished studies page, prints an anonymous summary to share, and deletes the folder afterwards. The zoom levels and the type styles are tuned on it, and the owner approves the look before step 4. Done on 2026-12-02 with a first export of 19 thoughts over 84 months: the zoom levels became relative to the archive, long empty stretches fold away, and the owner approved the look.
2. **Background step** (#61): links, constellations and positions saved; the rebuild rules; "rebuild space" in settings → general.
3. **Hiding a concept** (#62): the menu entry, the hidden list, and the filtering.
4. **The Metal view** (#63): globes, words with depth blur, links, dots, camera, picking with the reading panel, zoom levels with names, stepping inside a globe. It replaces today's list and closes #43.
5. **Neurons and signals** (#64): branches from real links, signals from recent activity and new thoughts, the pause rules.
6. **Timeline** (#65): slider, play, and the growing globes.
7. **Cards and the path** (#66).
8. **VoiceOver and keyboard** (#67).

Steps 2 and 3 don't need step 1. Step 4 waits for its approval.

## Why
- **Globes:** in the free word cloud, constellations blur into each other. As globes each group is a place, so you can tell what belongs together at a glance (owner, 2026-12-02).
- **One view:** several looks multiply the work to build, test and tune, and in space your sense of where things are matters more than variety.
- **Metal:** RealityKit has no thin lines and no per-word blur, so the look would change; a web view is ruled out by ADR 0001. The app has no 3D code yet, so neither option had a head start.
- **Stable positions:** you build a map in your head ("work is up and to the right"). A map that reshuffles on every new thought throws that away.
- **Honest motion and computed names:** ADR 0006. Branches that point at real links, signals that follow real activity and names made of your own words say something true; random motion and generated titles would not.
- **A structure-only export for step 1:** the local index database is protected only by macOS keeping other apps out (ADR 0010). Anything exported leaves that protection, so it holds no thought text, is deleted afterwards, and what reaches anyone else is an anonymous summary.
