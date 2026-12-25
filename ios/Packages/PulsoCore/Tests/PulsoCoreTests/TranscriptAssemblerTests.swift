import Testing
@testable import PulsoCore

@Suite("Transcript assembler")
struct TranscriptAssemblerTests {
    /// Each part is what the recognizer returned before a pause; the last one is still open.
    func text(_ parts: String...) -> String {
        var assembler = TranscriptAssembler()
        for part in parts { assembler.update(with: part, endsUtterance: part != parts.last) }
        return assembler.text
    }

    @Test func partialResultsReplaceEachOther() {
        var assembler = TranscriptAssembler()
        for partial in ["Almuerzo", "Almuerzo quince", "Almuerzo 15 mil"] {
            assembler.update(with: partial, endsUtterance: false)
        }
        assembler.update(with: "", endsUtterance: true)
        #expect(assembler.text == "Almuerzo 15 mil")
    }

    @Test func wordsBeforeAPauseAreKept() {
        #expect(text("Me gasté 20 mil", "mercado") == "Me gasté 20 mil mercado")
        #expect(text("A Juan le pasé 20 mil", "ayer") == "A Juan le pasé 20 mil ayer")
        #expect(text("Almuerzo 15 mil", "almuerzo con Ana") == "Almuerzo 15 mil almuerzo con Ana")
        #expect(text("Taxi", "20 mil", "ayer") == "Taxi 20 mil ayer")
    }

    @Test func wholeTextIsNotRepeated() {
        #expect(text("Almuerzo 15 mil", "Almuerzo 15 mil ayer") == "Almuerzo 15 mil ayer")
        #expect(text("quince mil almuerzo", "15 mil almuerzo ayer") == "15 mil almuerzo ayer")
        #expect(text("almuerzo, 15 mil", "Almuerzo 15 mil con Ana") == "Almuerzo 15 mil con Ana")
    }
}
