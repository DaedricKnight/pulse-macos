import SwiftUI

struct LanguagePage: View {
    @Binding var language: MonitorLanguage
    let theme: MonitorTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(language.text(.interfaceLanguage))
                .font(.system(size: 30, weight: .semibold))
                .tracking(-0.7)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(MonitorLanguage.allCases) { option in
                    let isSelected = language == option
                    Button {
                        language = option
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(isSelected ? theme.cpu : theme.secondary)
                                .accessibilityHidden(true)
                            Text(option.nativeName)
                                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    if option != MonitorLanguage.allCases.last {
                        Rectangle().fill(theme.border).frame(height: 1).padding(.leading, 14)
                    }
                }
            }
            .background(theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border).allowsHitTesting(false)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .topLeading)
        .padding(23)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
