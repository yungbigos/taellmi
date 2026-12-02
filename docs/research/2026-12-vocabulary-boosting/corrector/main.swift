import Foundation
let a = CommandLine.arguments
let terms = try String(contentsOfFile: a[1], encoding: .utf8).split(separator: "\n").map { VocabularyTerm(text: String($0)) }
let c = VocabularyCorrector(terms: terms, minSimilarityForNames: 0.6, minSimilarityOtherWords: 0.8)
for line in try String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n") where line.contains("\tRAW\t") {
    let p = line.split(separator: "\t", omittingEmptySubsequences: false)
    let r = c.correct(String(p[2]), using: NaturalLanguageClassifier())
    if !r.corrections.isEmpty { print("\(p[0])\t" + r.corrections.map { "\($0.from)→\($0.to)" }.joined(separator: ", ")) }
}
