import SwiftUI

struct DJView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Text("DJApp")
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(.white)
        }
    }
}

#Preview { DJView() }
