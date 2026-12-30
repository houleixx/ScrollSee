import SwiftUI

struct JoinPicker: View {
    let select: (JoinDirection?) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let panel = RoundedRectangle(cornerRadius: 28, style: .continuous)
        ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
        }
        .frame(maxWidth: 430)
        .background(Color.panel, in: panel)
        .overlay(panel.strokeBorder(scheme == .dark ? Color.cardEdge : Color.clear))
        .clipShape(panel)
        .padding(.horizontal, 20)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { select(nil) }
    }

    private var content: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text(tr("选择拼接方式")).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { select(nil) } label: {
                    Image(systemName: "xmark").font(.footnote.bold())
                        .foregroundStyle(.secondary).frame(width: 30, height: 30)
                        .background(.primary.opacity(0.06), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("取消"))
            }
            .padding(.leading, 6).padding(.trailing, -7)
            option(.vertical, title: tr("上下拼接"), detail: tr("自动去重"))
            option(.horizontal, title: tr("左右拼接"), detail: tr("等高并排"))
        }
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 18)
    }

    private func option(_ direction: JoinDirection, title: String, detail: String) -> some View {
        Button { select(direction) } label: {
            HStack(spacing: 13) {
                VStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2.5)
                            .strokeBorder(Color.flatAction, lineWidth: 1.8)
                            .frame(width: 25, height: 10)
                    }
                }
                .rotationEffect(.degrees(direction == .vertical ? 0 : 90))
                .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(title).font(.body.weight(.semibold))
                        Spacer(minLength: 8)
                        Text(detail).font(.subheadline).foregroundStyle(Color.detailInk)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.body.weight(.semibold))
                        Text(detail).font(.subheadline).foregroundStyle(Color.detailInk)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(scheme == .dark ? Color.actionInk : Color(red: 0.07, green: 0.18, blue: 0.17))
            .padding(.horizontal, 17).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(JoinOptionStyle())
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

private struct JoinOptionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let fill = scheme == .dark ? Color.controlFill : Color(red: 0.90, green: 0.965, blue: 0.95)
        return configuration.label
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(fill)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.flatAction.opacity(pressed ? 0.14 : 0))
                    }
            }
            .scaleEffect(pressed && !reduceMotion ? 0.975 : 1)
            .animation(pressed || reduceMotion ? .easeOut(duration: 0.08) : .snappy(duration: 0.28), value: pressed)
    }
}
