import SwiftUI

struct SessionRootView: View {
    @EnvironmentObject var vm: StandUpViewModel

    var body: some View {
        ZStack {
            if vm.ui.phaseKind == .finished, let score = vm.ui.score {
                if let group = vm.ui.groupReport, group.members.count >= 2 {
                    GroupResultCardView(report: group)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                } else {
                    ResultCardView(score: score)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            } else {
                SessionCardView()
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            if vm.ui.phaseKind == .finished {
                CrowdHypeOverlay()
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: vm.ui.phaseKind == .finished)
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
