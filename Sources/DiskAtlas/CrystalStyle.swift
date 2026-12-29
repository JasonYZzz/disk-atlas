import SwiftUI

struct CrystalSurface: View {
  var isButton = false
  var primary = false
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: isButton ? 19 : 21, style: .continuous)
    shape.fill(primary ? Color(hex: 0x0071E3) : .white)
      .overlay(shape.strokeBorder(.black.opacity(isButton ? 0.08 : 0.045), lineWidth: 1))
      .shadow(
        color: .black.opacity(isButton ? 0.04 : 0.045), radius: isButton ? 3 : 13,
        y: isButton ? 2 : 6)
  }
}

struct CrystalMark: View {
  var body: some View {
    ZStack {
      ForEach(0..<3) { i in
        Ellipse()
          .fill(
            LinearGradient(
              colors: [Color(hex: 0x616164), Color(hex: 0x28282A), Color(hex: 0x141416)],
              startPoint: .topLeading, endPoint: .bottomTrailing)
          )
          .overlay(Ellipse().stroke(.white, lineWidth: 1))
          .frame(width: 29, height: 14)
          .offset(y: CGFloat(1 - i) * 6)
      }
    }.frame(width: 31, height: 30)
  }
}

struct CrystalPlaceholder: View {
  let symbol: String
  let title: String
  var detail = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var expanded = false

  var body: some View {
    VStack(spacing: 12) {
      ZStack {
        ForEach(0..<3) { i in
          RoundedRectangle(cornerRadius: 15)
            .fill(Theme.crystal.swatch([2, 1, 4][i]).gradient)
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.75)))
            .shadow(color: .black.opacity(0.13), radius: 4, y: 4)
            .rotationEffect(.degrees(expanded ? Double(i - 2) * 14 : 0))
            .offset(x: expanded ? CGFloat(i - 1) * 12 : 12, y: expanded ? CGFloat(2 - i) * -8 : 0)
        }
        Image(systemName: symbol).font(.system(size: 30, weight: .medium))
          .foregroundStyle(.white).offset(x: 12)
      }.frame(width: 84, height: 60).padding(.bottom, 14).accessibilityHidden(true)
      Text(title).font(.title3.bold())
      if !detail.isEmpty { Text(detail).foregroundStyle(Theme.crystal.muted) }
    }
    .onAppear {
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.32)) { expanded = true }
    }
    .multilineTextAlignment(.center).padding(28)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
