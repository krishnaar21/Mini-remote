import SwiftUI

/**
 * The Assistant screen (Android / Google TV): stays open across questions, like holding the TV
 * remote's Assistant key. Tap the mic to ask again; Back and Home steer the TV meanwhile.
 * Closing it (×, or swiping it down) ends the conversation.
 */
struct AssistantSheet: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false
    private struct Steer { let key: RemoteKey; let symbol: String; let label: String }
    private static let steer = [Steer(key: .back, symbol: "chevron.backward", label: "Back"), Steer(key: .home, symbol: "house", label: "Home")]

    var body: some View {
        let on = vm.listening
        let tint = on ? accent : T.ink
        VStack(spacing: 0) {
            HStack {
                Spacer().frame(width: 44)
                Text("Assistant").font(.system(size: 18, weight: .semibold)).foregroundStyle(T.ink)
                    .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                Button { vm.closeAssistant() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(T.ink)
                        .frame(width: 44, height: 44).background(Circle().fill(T.high))
                }
                .buttonStyle(Pressable())
                .accessibilityLabel("Close")
            }
            .padding(.top, 14).padding(.bottom, 10)

            // The mic, in soft rings that breathe while the TV is listening.
            ZStack {
                Circle().fill(tint.opacity(0.08)).frame(width: 132, height: 132)
                    .scaleEffect(on && breathe && !reduceMotion ? 1.12 : 1)
                    .animation(on && !reduceMotion ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: breathe)
                Circle().fill(tint.opacity(0.14)).frame(width: 100, height: 100)
                Button { if on { vm.voiceStop() } else { vm.voiceStart() } } label: {
                    Image(systemName: "mic.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(tint)
                        .frame(width: 76, height: 76).background(Circle().fill(T.high))
                }
                .buttonStyle(Pressable())
                .accessibilityLabel(on ? "Stop listening" : "Ask the Assistant")
            }
            .frame(height: 150)
            .onAppear { breathe = true }

            Text(on ? "Listening…" : "Tap the mic to ask a follow-up")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(T.ink).multilineTextAlignment(.center)
                .padding(.top, 14)
            Text(on ? "Speak to your TV. It stops when you pause." : "Answers show on the TV. Stays open until you close it.")
                .font(.system(size: 13.5)).foregroundStyle(T.muted).multilineTextAlignment(.center)
                .padding(.top, 6).padding(.bottom, 24)

            // Steer the TV without leaving the Assistant.
            HStack(spacing: 12) {
                ForEach(Self.steer, id: \.label) { s in
                    let (key, symbol, label) = (s.key, s.symbol, s.label)
                    Button { vm.press(key) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                            Text(label).font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundStyle(T.ink).frame(maxWidth: .infinity).frame(height: 54)
                        .background(RoundedRectangle(cornerRadius: 16).fill(T.high))
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel(label)
                }
            }
        }
        .padding(.horizontal, 24).padding(.bottom, Foot.margin)
        .animation(.easeOut(duration: 0.2), value: on)
        .fitSheet(center: true)
    }
}
