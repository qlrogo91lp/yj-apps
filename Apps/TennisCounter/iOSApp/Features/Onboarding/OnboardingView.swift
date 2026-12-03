import SwiftUI

/// 첫 실행(및 온보딩 버전이 오른 업데이트 직후)에 뜨는 5페이지.
///
/// 1~3은 워치 사용법, 4는 공유, 마지막은 건강 앱 연결이다. 시트가 아니라 루트 교체로 띄운다 —
/// 시트는 당겨서 닫히고 그러면 플래그가 안 남는다.
struct OnboardingView: View {
    var healthOnly = false
    let onFinished: (Bool) -> Void

    @State private var page = 0
    private let lastPage = 4

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button(String(localized: "onboarding_skip")) { onFinished(false) }
                        .foregroundStyle(.secondary)
                        .padding()
                }
                .frame(height: 44)

                TabView(selection: $page) {
                    if !healthOnly {
                        OnboardingScreenshotPage(
                            imageName: "OnboardingCrown",
                            videoName: "onboarding-crown",
                            isActive: page == 0,
                            title: String(localized: "onboarding_crown_title"),
                            message: String(localized: "onboarding_crown_body")
                        )
                        .tag(0)

                        OnboardingScreenshotPage(
                            imageName: "OnboardingSwipe",
                            videoName: "onboarding-swipe",
                            isActive: page == 1,
                            title: String(localized: "onboarding_swipe_title"),
                            message: String(localized: "onboarding_swipe_body")
                        )
                        .tag(1)

                        OnboardingScreenshotPage(
                            imageName: "OnboardingComplication",
                            title: String(localized: "onboarding_complication_title"),
                            message: String(localized: "onboarding_complication_body")
                        ) {
                            OnboardingComplicationRing()
                        }
                        .tag(2)

                        OnboardingScreenshotPage(
                            imageName: "OnboardingShare",
                            title: String(localized: "onboarding_share_title"),
                            message: String(localized: "onboarding_share_body")
                        )
                        .tag(3)
                    }
                    OnboardingScreenshotPage(
                        imageName: "OnboardingHealth",
                        title: String(localized: "onboarding_health_title"),
                        message: String(localized: "onboarding_health_body")
                    )
                    .tag(healthOnly ? 0 : lastPage)

                }
                .tabViewStyle(.page(indexDisplayMode: healthOnly ? .never : .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button {
                    if !healthOnly, page < lastPage {
                        withAnimation { page += 1 }
                    } else {
                        onFinished(true)
                    }
                } label: {
                    Text(!healthOnly && page < lastPage
                        ? String(localized: "onboarding_next")
                        : String(localized: "onboarding_health_connect"))
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 24)
            }
        }
    }
}

#Preview {
    OnboardingView(onFinished: { _ in })
}
