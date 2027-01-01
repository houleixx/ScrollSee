import SwiftUI

struct Tutorial: View {
    @Environment(\.colorScheme) private var scheme
    var allowsEdgeDismiss = false
    let finish: () -> Void
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: Bool

    private let pages = [
        (
            tr("长按屏幕录制"), tr("打开要截取的页面，从右上角下拉控制中心。长按圆点录制按钮，别直接轻点。"),
            tr("没有这个按钮？请先在控制中心添加「屏幕录制」。")
        ),
        (
            tr("选择 ScrollSee"), tr("勾选 ScrollSee，轻点「开始直播」。倒计时结束前，收起控制中心。"),
            tr("画面仅在本机处理，不录音。开始前请隐藏敏感信息。")
        ),
        (
            tr("慢慢向上滑动"), tr("滑到想截的位置就可以停止，不用等通知。"),
            tr("结束后，轻点通知或返回 ScrollSee 查看长图。")
        ),
    ]

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("ScrollSee").font(.system(.title2, design: .rounded, weight: .bold))
                Spacer()
                Button(tr("跳过"), action: finish).frame(minHeight: 44)
            }
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    let item = pages[index]
                    ScrollView {
                        VStack(spacing: 18) {
                            diagram(index)
                                .frame(maxWidth: .infinity).frame(height: 238)
                                .background(
                                    LinearGradient(
                                        colors: scheme == .dark ? Color.captureGradient : [
                                            Color(red: 0.015, green: 0.22, blue: 0.26),
                                            Color(red: 0, green: 0.62, blue: 0.54),
                                        ], startPoint: .bottomLeading, endPoint: .topTrailing)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 30))
                                .accessibilityHidden(true)
                            Text(String(format: tr("第 %lld 步，共 3 步"), index + 1))
                                .font(.subheadline.bold()).foregroundStyle(Color.lagoon)
                                .padding(.top, 6)
                            Text(item.0).font(.title.bold()).accessibilityAddTraits(.isHeader)
                                .accessibilityFocused($focused)
                            Text(item.1).font(.body).lineSpacing(5)
                            if index == 2 {
                                Label {
                                    Text(tr("点屏幕顶部的红色标记，手动结束直播。"))
                                        .multilineTextAlignment(.leading)
                                } icon: {
                                    Image(systemName: "record.circle").foregroundStyle(.red)
                                }
                                .font(.headline)
                                .padding(12)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                                .accessibilityElement(children: .combine)
                            }
                            Text(item.2).font(.subheadline).foregroundStyle(Color.detailInk).lineSpacing(4)
                        }.multilineTextAlignment(.center).padding(.horizontal, 2)
                    }.scrollBounceBehavior(.basedOnSize).tag(index)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { i in
                    Capsule().fill(Color.lagoon.opacity(page == i ? 1 : 0.2))
                        .frame(width: page == i ? 24 : 7, height: 7)
                }
            }.accessibilityHidden(true)
            HStack(spacing: 14) {
                if page > 0 {
                    Button {
                        change(-1)
                    } label: {
                        Image(systemName: "chevron.left").frame(width: 54, height: 54)
                            .background(scheme == .dark ? Color.actionFill : Color.screen, in: Circle())
                    }.accessibilityLabel(tr("上一步"))
                }
                Button {
                    if page == 2 { finish() } else { change(1) }
                } label: {
                    Text(page == 2 ? tr("开始使用") : tr("下一步")).font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Color.primaryFill, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.buttonEdge, lineWidth: 1))
                        .foregroundStyle(Color.primaryInk)
                }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(Color.page).tint(.flatAction)
        .edgeSwipeClose(enabled: allowsEdgeDismiss, action: finish)
    }

    private func change(_ amount: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) { page += amount }
        focused = true
    }

    @ViewBuilder private func diagram(_ index: Int) -> some View {
        Group {
            switch index {
            case 0:
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "airplane")
                        Image(systemName: "wifi")
                        Image(systemName: "antenna.radiowaves.left.and.right")
                    }.font(.title2).frame(width: 184, height: 52).background(.white.opacity(0.18), in: Capsule())
                    HStack(spacing: 12) {
                        ForEach(["flashlight.off.fill", "record.circle", "camera.fill"], id: \.self) { icon in
                            let record = icon == "record.circle"
                            Image(systemName: icon).font(.system(size: record ? 33 : 22))
                                .foregroundStyle(record ? Color.black : Color.white)
                                .frame(width: 54, height: 54)
                                .background(.white.opacity(record ? 1 : 0.19), in: Circle())
                                .overlay { if record { Circle().stroke(.mint, lineWidth: 3).padding(-5) } }
                        }
                    }
                    Image(systemName: "hand.tap.fill").font(.largeTitle).offset(x: 4, y: -9)
                }.offset(y: 16)
            case 1:
                VStack(spacing: 15) {
                    Text(tr("屏幕录制")).font(.headline)
                    HStack {
                        Image(systemName: "viewfinder")
                        Text("ScrollSee").bold()
                        Spacer()
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                    }.padding(14).background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 15))
                    Text(tr("开始直播")).font(.headline).foregroundStyle(.mint)
                }.padding(20).frame(width: 245).background(
                    .black.opacity(0.42), in: RoundedRectangle(cornerRadius: 27))
            default:
                HStack(spacing: 26) {
                    VStack(alignment: .leading, spacing: 10) {
                        Capsule().fill(.red).frame(width: 44, height: 12).frame(
                            maxWidth: .infinity, alignment: .center)
                        ForEach(0..<3) { i in
                            RoundedRectangle(cornerRadius: 5).fill(Color.lagoon.opacity(0.26)).frame(
                                width: 96, height: 22)
                            Capsule().fill(Color.lagoon.opacity(0.65)).frame(width: i == 1 ? 50 : 76, height: 6)
                        }
                    }.padding(14).frame(width: 124).background(.white, in: RoundedRectangle(cornerRadius: 19))
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.up").font(.system(size: 45, weight: .medium))
                        Image(systemName: "hand.point.up.left.fill").font(.largeTitle)
                    }
                }
            }
        }.foregroundStyle(.white).dynamicTypeSize(...DynamicTypeSize.large)
    }
}

struct WebShareGuide: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    step("square.and.arrow.up", tr("在浏览器中分享"),
                         tr("打开要截图的网页，点「分享」，在应用列表里选择 ScrollSee。找不到时，滑到列表末尾点「更多」。"))
                    step("paperplane", tr("发送网页链接"),
                         tr("确认网址后，点「发送到 ScrollSee」，再点「完成」。"))
                    step("camera.viewfinder", tr("打开 ScrollSee"),
                         tr("网页会自动载入。等页面加载完成，点「截取整页」即可预览长图。"))
                }
                .padding(22)
            }
            .background(Color.page)
            // Attach to the visible sheet content, not its navigation container.
            .edgeSwipeClose { dismiss() }
            .accessibilityIdentifier("webShareGuideScroll")
            .navigationTitle(tr("网页分享教程"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("完成")) { dismiss() }
                }
            }
        }
        .tint(.flatAction)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func step(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3).foregroundStyle(scheme == .dark ? Color.iconInk : Color.lagoon)
                .frame(width: 40, height: 40)
                .background(scheme == .dark ? Color.iconFill : Color.actionFill, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).lineSpacing(3).foregroundStyle(Color.detailInk)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
