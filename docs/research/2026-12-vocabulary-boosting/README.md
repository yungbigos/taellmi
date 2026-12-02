# Vocabulary boosting: how to re-run

The measurement behind [../2026-12-vocabulary-boosting.md](../2026-12-vocabulary-boosting.md). Everything is invented: sentences, names, voice (macOS Anna).

1. Models into a scratch folder: `TAELLMI_MODELS_DIR=<dir> scripts/download-model.sh parakeet-tdt-0.6b-v3`, plus the CTC model `FluidInference/parakeet-ctc-110m-coreml` at revision `accdafd8cf8a2ff1cabe3c11e54416b405d409aa` into `<dir>/parakeet-ctc-110m` (only `MelSpectrogram.mlmodelc/`, `AudioEncoder.mlmodelc/`, `vocab.json`, `tokenizer.json`).
2. Clips: `./make-clips.sh <audio-dir>`
3. Boosting: `cd harness && swift build -c release`, then
   `MINSIM=0.7 .build/release/BoostEval <dir> <audio-dir> ../sentences.tsv ../vocab-large.txt`
   (`MINSIM` raises FluidAudio's similarity floor; `MODE=short|strict` selects its stricter rescorer presets).
4. The app's own corrector on the same raw transcripts: copy `Domain/Vocabulary.swift`, `Domain/KoelnerPhonetik.swift` and `SystemServices/NaturalLanguageClassifier.swift` (without `import Domain`) next to `corrector/main.swift`, `swiftc -O -o corr *.swift`, then `./corr ../vocab-large.txt <BoostEval output>`.

`vocab-small.txt` holds 17 names, 15 of them spoken in the clips. `vocab-large.txt` adds 103 names that are never spoken, the size of a Contacts list. All names and sentences are invented.
