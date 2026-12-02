# Vocabulary boosting in Parakeet (December 2026)

**Question:** should the final transcriber get the Vocabulary while it transcribes (FluidAudio's CTC vocabulary boosting), so names are recognised instead of corrected afterwards?

**Answer: no, not with the models that exist today.** On German speech, boosting invents names in ordinary sentences ("habe" → "Hauke", "alle" → "Kalle", "kalt" → "Kalin"). At the setting where it mostly stops doing that, it fixes only what the existing corrector (Kölner Phonetik with the silent r, #70) already fixes. It would cost a second, English-only model (98 MB) and make final transcription three to four times slower. Nothing was built. The harness and test data are in [2026-12-vocabulary-boosting/](2026-12-vocabulary-boosting/README.md). All names here are invented.

## What boosting is in FluidAudio 0.17.7

- Parakeet TDT v3 (our model) has no way to take a word list. FluidAudio's `CustomVocabularyTerm.tokenIds` look like decode-time biasing, but nothing in the TDT decoder reads them.
- What exists is **CTC keyword spotting plus rescoring** (NeMo's CTC word spotter). A second acoustic model scores each Vocabulary term against the audio. A word in the transcript is replaced when the term scores better there and is spelled similarly enough (Levenshtein similarity ≥ a floor, 0.55 by default for 11–100 terms).
- For a 0.6B TDT model the second model is `FluidInference/parakeet-ctc-110m-coreml` (or the 0.6B CTC). Files needed: `MelSpectrogram.mlmodelc`, `AudioEncoder.mlmodelc`, `vocab.json`, `tokenizer.json`, **98 MB**, CC-BY-4.0.
- **Both CTC models are English-only** (model card `language: en`, 1,024 English sub-word tokens). The only other CTC model FluidInference publishes is Mandarin. "Kalin" is spotted as the English pieces `▁k al in`.
- `VocabularyBoostingSession` always reads the tokenizer from FluidAudio's own cache folder (`Application Support/FluidAudio/Models/…`), not from a folder we pass. Using it from tällmi's models folder would mean calling `CtcKeywordSpotter` and `VocabularyRescorer` directly.
- The rescorer rebuilds the text from word timings and drops punctuation next to a replacement ("zieht." → "Piet").

## Test

- 23 invented German sentences, spoken by macOS's German voice Anna at different speeds:
  - 14 with names from an invented list (Kalin, Jorinde, Kasimir, Ylvi, Thorben, Svea, Femke, Joris, Ronja, Kjell, Mareike, Ilka, Wiebke, Tjark, Oda);
  - 9 without names but with words close to them ("kalt in", "Kassel", "Kerl", "See").
- The other German system voices (Eddy, Flo, Reed, Sandy, Shelley) are unclear enough that Parakeet switches to English for whole sentences. Those clips were dropped.
- Two Vocabularies:
  - **small**: 17 names, 15 of them spoken;
  - **large**: the same plus 103 names that are never spoken, the size of a Contacts list. "Karlene" is one of them.
- Raw Parakeet v3 got 9 of 19 name mentions wrong and everything else right:
  - Karlin (×3, for Kalin), the extra-r mishearing the owner reports with a real name;
  - Ulwi (Ylvi), Torben, Zvea (Svea), Shell (Kjell), Tjagd (Tjark), Oder (Oda).
- The corrector is today's `VocabularyCorrector` from main, with the seed thresholds (0.6 for names, 0.8 for other nouns), run on the same raw transcripts.

## Results

Fixes are name errors corrected. False changes are correct words turned into a name.

| Setting | Small list: fixes | Small list: false changes | Large list: fixes | Large list: false changes |
|---|---|---|---|---|
| FluidAudio default (floor 0.55) | 7 of 9 | 11 ("haben" → Thorben ×5, "Park" → Tjark, "kalt" → Kalin, "Kerl" → Kjell, …) | 6 of 9 | 25 ("Heute" → Bente, "habe" → Hauke ×4, "beim" → Berit ×2, "Kassel" → Lasse, "kalt" → Malte, …) |
| FluidAudio "short vocabulary" and "no rescue" presets | same as default | same | same | same |
| Floor 0.70 | 5 of 9 | 0 | 5 of 9 | 4 ("seit" → Veit, "Zeit" → Veit, "gesehen" → Gesche, "alle" → Kalle) |
| Floor 0.80 | 4 of 9 | 0 | 4 of 9 | 1 ("alle" → Kalle) |
| **tällmi's corrector on main** | **4 of 9** | **0** | **1 of 9** (4 of 9 without "Karlene" in the list) | **0** |

- **The fixes at floor 0.80 are the corrector's fixes:** Karlin → Kalin ×3 and Torben → Thorben. At 0.70, boosting adds Zvea → Svea, and with a Contacts-sized list it also adds false names.
- **The fixes only boosting makes** (Shell → Kjell, Tjagd → Tjark) need the 0.55 floor. That is where it makes up names everywhere.
- **The one place boosting does better** is a list holding two names that sound alike without the r (here "Kalin" and "Karlene"). The corrector then changes nothing, by design. Boosting picks the right one, because it listens to the audio. That is not worth a second model and the false names that come with it.
- **A mishearing far from the name** ("Karlene" for "Kalin", similarity 0.57) passes only the default floor. Boosting cannot fix it without also changing "habe" to "Hauke". The corrector catches it through the silent r instead.
- **Speed on 60 s of clips:**
  - Parakeet: 0.95 s;
  - CTC pass plus rescoring: 2.4 s with 17 terms, 3.1 s with 120;
  - the CTC model takes about 13 s to load the first time (Core ML compile).

## Limits of this test

- The audio is synthetic. Real speech, with your own accent and background noise, may be misheard differently. The false names, though, come from ordinary words that Parakeet transcribed correctly. More noise would make that worse, not better.
- One voice, 23 sentences. Enough to see the false names, not enough for exact rates.

## What would change the answer

- A **German or multilingual CTC model** for FluidAudio. The harness can measure it in minutes.
- **Decode-time biasing in the TDT decoder.** FluidAudio has a field for it (`tokenIds`) but no implementation. It would use Parakeet's own multilingual tokens and need no second model.
- Until then, names that don't sound like what Parakeet hears are better handled by letting the user say how a name is misheard. That would be an alias in the Vocabulary, which the corrector matches exactly.
