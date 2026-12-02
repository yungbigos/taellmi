import FluidAudio
import Foundation

// usage: BoostEval <modelsDir> <audioDir> <sentences.tsv> <vocab.txt>
let args = CommandLine.arguments
let models = URL(fileURLWithPath: args[1])
let audioDir = URL(fileURLWithPath: args[2])
let lines = try String(contentsOfFile: args[3], encoding: .utf8).split(separator: "\n")
let vocabWords = try String(contentsOfFile: args[4], encoding: .utf8).split(separator: "\n").map(String.init).filter { !$0.isEmpty }

let tdtDir = models.appendingPathComponent("parakeet-tdt-0.6b-v3")
let ctcDir = models.appendingPathComponent("parakeet-ctc-110m")

let asrModels = try await AsrModels.loadLocal(from: tdtDir, version: .v3, encoderPrecision: ParakeetEncoderPrecision(rawValue: "int8-v2")!)
let manager = AsrManager(config: .default, models: asrModels)

let t0 = Date()
let ctcModels = try await CtcModels.loadDirect(from: ctcDir, variant: .ctc110m)
let tokenizer = try await CtcTokenizer.load(from: ctcDir)
let terms = vocabWords.map { CustomVocabularyTerm(text: $0, ctcTokenIds: tokenizer.encode($0)) }
let vocabulary = CustomVocabularyContext(terms: terms)
let spotter = CtcKeywordSpotter(models: ctcModels, blankId: ctcModels.vocabulary.count)
let mode = ProcessInfo.processInfo.environment["MODE"] ?? "default"
let rcfg: VocabularyRescorer.Config
switch mode {
case "short": rcfg = .init(shortTermCbwTaperPivot: 5, spotterRescueMinSimilarity: 0.30, spotterRescueMultiWordMinSimilarity: 0.50)
case "strict": rcfg = .init(shortTermCbwTaperPivot: 5, spotterRescueEnabled: false)
default: rcfg = .default
}
let rescorer = try await VocabularyRescorer.create(spotter: spotter, vocabulary: vocabulary, config: rcfg, ctcModelDirectory: ctcDir)
let sizeConfig = ContextBiasingConstants.rescorerConfig(forVocabSize: terms.count)
let minSim = max(sizeConfig.minSimilarity, Float(ProcessInfo.processInfo.environment["MINSIM"] ?? "0") ?? 0, vocabulary.minSimilarity)
FileHandle.standardError.write("ctc load \(Date().timeIntervalSince(t0))s, terms \(terms.count), minSim \(minSim), cbw \(sizeConfig.cbw)\n".data(using: .utf8)!)
for w in vocabWords.prefix(6) { FileHandle.standardError.write("  \(w) -> \(tokenizer.encode(w).map { ctcModels.vocabulary[$0] ?? "?" })\n".data(using: .utf8)!) }

var tdtTime = 0.0, ctcTime = 0.0
for line in lines {
    let parts = line.split(separator: "\t").map(String.init)
    let id = parts[0], expected = parts[2]
    let url = audioDir.appendingPathComponent("\(id).wav")
    var state = try TdtDecoderState(decoderLayers: await manager.decoderLayerCount)
    let a = Date()
    let result = try await manager.transcribe(url, decoderState: &state)
    tdtTime += Date().timeIntervalSince(a)
    let samples = try AudioConverter().resampleAudioFile(url)
    let b = Date()
    let spot = try await spotter.spotKeywordsWithLogProbs(audioSamples: samples, customVocabulary: vocabulary, minScore: nil)
    let out = rescorer.ctcTokenRescore(transcript: result.text, tokenTimings: result.tokenTimings ?? [], logProbs: spot.logProbs,
        frameDuration: spot.frameDuration, cbw: sizeConfig.cbw, marginSeconds: 0.5, minSimilarity: minSim)
    ctcTime += Date().timeIntervalSince(b)
    let boosted = out.wasModified ? out.text : result.text
    let repl = out.replacements.filter(\.shouldReplace).map { "\($0.originalWord)→\($0.replacementWord ?? "")" }.joined(separator: ", ")
    let spotted = spot.detections.map { "\($0.term.text)(\(String(format: "%.1f", $0.score)))" }.joined(separator: " ")
    print("\(id)\tEXPECTED\t\(expected)\n\(id)\tRAW\t\(result.text)\n\(id)\tBOOSTED\t\(boosted)\n\(id)\tREPL\t\(repl)\n\(id)\tSPOTTED\t\(spotted)\n")
}
FileHandle.standardError.write("tdt \(tdtTime)s, ctc+rescore \(ctcTime)s\n".data(using: .utf8)!)
