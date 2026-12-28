import SwiftUI

/// The choice, its summary and its consequence each have the same center axis.
/// Changing the choice never changes the size of the action row or either label.
struct StopConfirmation: View {
    let title: String
    let deleting: Bool
    let counts: String
    let skipHint: String
    @Binding var keep: Bool
    let cancel: () -> Void
    let confirm: () -> Void

    private let accent = Color(red: 0.04, green: 0.89, blue: 0.91)
    private let destructive = Color(red: 1, green: 0.39, blue: 0.36)
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 19, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if deleting && !counts.isEmpty {
                    Button {
                        keep.toggle()
                    } label: {
                        VStack(spacing: 5) {
                            HStack(spacing: 8) {
                                Image(systemName: keep ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20, weight: .medium))
                                    .symbolRenderingMode(.monochrome)
                                    .foregroundStyle(keep ? accent : Color.white.opacity(0.62))
                                    .frame(width: 21, height: 21)
                                    .accessibilityHidden(true)
                                Text("保留关联记录").font(.system(size: 16, weight: .medium))
                            }
                            Text(counts).font(.system(size: 13)).foregroundStyle(.white.opacity(0.72))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .padding(.vertical, 10)
                        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityValue(keep ? "已勾选" : "未勾选")
                    .padding(.vertical, 14)
                    ZStack {
                        Text("仅从当天行程移除这一站。").opacity(keep ? 1 : 0).accessibilityHidden(!keep)
                        Text("以上记录也会一起删除。").foregroundStyle(Color(red: 1, green: 0.61, blue: 0.35))
                            .opacity(keep ? 0 : 1).accessibilityHidden(keep)
                    }
                    .font(.system(size: 14)).foregroundStyle(.white.opacity(0.82))
                } else {
                    Text(deleting ? "仅从当天行程移除这一站。" : skipHint)
                        .font(.system(size: 15)).foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 18)
            Rectangle().fill(.white.opacity(0.16)).frame(height: 0.5)
            HStack(spacing: 0) {
                action("取消", color: .white, perform: cancel)
                action(deleting ? "确认删除" : "确认跳过", color: deleting ? destructive : accent, perform: confirm)
            }
            .overlay { Rectangle().fill(.white.opacity(0.16)).frame(width: 0.5).allowsHitTesting(false) }
        }
        .frame(maxWidth: 302)
        .foregroundStyle(Color.white)
        .background(Color(white: 0.115).opacity(0.85))
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.13), lineWidth: 0.7)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, cancel)
    }

    private func action(_ text: String, color: Color, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(text).font(.system(size: 17, weight: .medium))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
