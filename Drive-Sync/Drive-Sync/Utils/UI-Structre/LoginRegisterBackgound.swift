import SwiftUI

struct CutCornerShape: Shape {
    var cornerRadius: CGFloat = 20
    var cutSize: CGFloat = 50 // Größe der schrägen Ecke
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        
        // Start oben links (nach der schrägen Ecke)
        path.move(to: CGPoint(x: cutSize, y: 0))
        
        // Obere Kante zur rechten Seite
        path.addLine(to: CGPoint(x: rect.width - cornerRadius, y: 0))
        
        // Oben rechts Rundung
        path.addArc(
            center: CGPoint(x: rect.width - cornerRadius, y: cornerRadius),
            radius: cornerRadius,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )
        
        // Rechte Seite runter
        path.addLine(to: CGPoint(x: rect.width, y: rect.height - cornerRadius))
        
        // Unten rechts Rundung
        path.addArc(
            center: CGPoint(x: rect.width - cornerRadius, y: rect.height - cornerRadius),
            radius: cornerRadius,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        
        // Unten nach links
        path.addLine(to: CGPoint(x: cornerRadius, y: rect.height))
        
        // Unten links Rundung
        path.addArc(
            center: CGPoint(x: cornerRadius, y: rect.height - cornerRadius),
            radius: cornerRadius,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        
        // Linke Seite hoch bis zur schrägen Ecke
        path.addLine(to: CGPoint(x: 0, y: cutSize))
        
        // Schräge Ecke zurück zum Start
        path.addLine(to: CGPoint(x: cutSize, y: 0))
        
        return path
    }
}
