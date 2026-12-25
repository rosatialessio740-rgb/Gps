import Foundation
import MapKit

enum ManeuverParser {
    static func symbolName(for instruction: String) -> String {
        let text = instruction.lowercased()
        if text.contains("destinaz") || text.contains("arriv") || text.contains("arrive") {
            return "flag.checkered"
        }
        if text.contains("inversione") || text.contains("u-turn") || text.contains("inversione a u") {
            return "arrow.uturn.down"
        }
        if text.contains("rotonda") || text.contains("rotatoria") || text.contains("roundabout") {
            return "arrow.triangle.turn.up.right.circle.fill"
        }
        if text.contains("tieni la sinistra") || text.contains("keep left") || text.contains("leggermente a sinistra") {
            return "arrow.up.left"
        }
        if text.contains("tieni la destra") || text.contains("keep right") || text.contains("leggermente a destra") {
            return "arrow.up.right"
        }
        if text.contains("sinistra") || text.contains("left") {
            return "arrow.turn.up.left"
        }
        if text.contains("destra") || text.contains("right") {
            return "arrow.turn.up.right"
        }
        if text.contains("uscita") || text.contains("exit") {
            return "arrow.up.right"
        }
        if text.contains("immett") || text.contains("rampa") || text.contains("merge") {
            return "arrow.merge"
        }
        return "arrow.up"
    }

    static func streetName(from step: MKRoute.Step) -> String {
        if let notice = step.notice, !notice.isEmpty {
            return notice
        }
        let instruction = step.instructions
        if let range = instruction.range(of: " su ", options: .caseInsensitive) {
            return String(instruction[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let range = instruction.range(of: " onto ", options: .caseInsensitive) {
            return String(instruction[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return instruction
    }

    static func italianInstruction(_ instruction: String) -> String {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Prosegui" }
        return trimmed
    }
}
