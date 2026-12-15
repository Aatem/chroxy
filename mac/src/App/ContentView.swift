import SwiftUI
import ChroxyShared

struct ContentView: View {
    @ObservedObject var vm: AppViewModel
    @Namespace private var tabPillNS
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.colorSchemeContrast) var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            windowBackdrop

            VStack(spacing: 0) {
                headerView
                    .padding(.horizontal, 18)
                    .padding(.top, 28)
                    .padding(.bottom, 10)

                if vm.showMoveToAppsBanner {
                    HStack(spacing: 10) {
                        Image(systemName: "info.circle.fill")
                            .font(.subheadline)
                            .foregroundColor(.accentColor)
                            .accessibilityHidden(true)
                        Text("Запущено не из папки «Программы» — для стабильной работы перенесите Chroxy в «Программы».")
                            .font(.caption)
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Перенести в Программы") { vm.moveToApplications() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(vm.isBusy)
                        Button {
                            vm.showMoveToAppsBanner = false
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                        .accessibilityLabel("Скрыть уведомление")
                        .disabled(vm.isBusy)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(
                        Color.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.10),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(
                                Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.55 : 0.24),
                                lineWidth: colorSchemeContrast == .increased ? 1.25 : 0.75
                            )
                    )
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
                }

                if let upd = vm.availableUpdate, upd.update_available, !vm.dismissedUpdateBanner {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.subheadline)
                            .foregroundColor(.accentColor)
                            .accessibilityHidden(true)
                        Text("Доступна новая версия Chroxy v\(upd.latest_version)")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Скачать") {
                            let target = upd.release_url.isEmpty ? upd.download_url : upd.release_url
                            if let url = URL(string: target) {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        Button {
                            vm.dismissedUpdateBanner = true
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                        .accessibilityLabel("Скрыть уведомление об обновлении")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Color.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.10),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(
                                Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.55 : 0.24),
                                lineWidth: colorSchemeContrast == .increased ? 1.25 : 0.75
                            )
                    )
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
                }

                glassTabBar
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)

                Group {
                    switch vm.activeTab {
                    case .setup: setupTab
                    case .lists: listsTab
                    case .check: checkTab
                    }
                }
                .padding(.horizontal, 18)

                Spacer(minLength: 6)

                footerView
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
            }
        }
        .frame(minWidth: 620, idealWidth: 670, minHeight: 640, idealHeight: 720)
        .onAppear { vm.startup() }
        .alert(vm.alertTitle, isPresented: $vm.showAlert) {
            Button("ОК", role: .cancel) {}
        } message: {
            Text(vm.alertMessage)
        }
        .confirmationDialog(
            "Полностью удалить конфигурацию Chroxy (службы, туннели, подписку, пароли, списки и логи) и вернуть всё в изначальное состояние?",
            isPresented: $vm.showUninstallConfirm, titleVisibility: .visible
        ) {
            Button("Удалить конфигурацию", role: .destructive) {
                vm.runAdminAction(["uninstall", NSHomeDirectory()], label: "Удаляем конфигурацию Chroxy...", switchToCheck: false)
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var windowBackdrop: some View {
        if #available(macOS 26.0, *) {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        } else if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        } else {
            ZStack {
                WindowVibrancyBackdrop()
                    .ignoresSafeArea()

                LinearGradient(
                    colors: [
                        Color.blue.opacity(0.10),
                        Color.cyan.opacity(0.06),
                        Color.indigo.opacity(0.07),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                RadialGradient(
                    colors: [Color.white.opacity(0.18), Color.clear],
                    center: .topLeading,
                    startRadius: 20,
                    endRadius: 430
                )
                .ignoresSafeArea()
            }
        }
    }

    private var glassTabBar: some View {
        HStack(spacing: 4) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                let selected = (vm.activeTab == tab)
                let inactiveTint = Color.primary.opacity(0.75)
                let shortcutKey: KeyEquivalent = tab == .setup ? KeyEquivalent("1") : (tab == .lists ? KeyEquivalent("2") : KeyEquivalent("3"))
                Button {
                    if reduceMotion {
                        vm.activeTab = tab
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            vm.activeTab = tab
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.icon)
                            .font(.caption.weight(.semibold))
                        Text(tab.title)
                            .font(.callout.weight(selected ? .semibold : .medium))
                    }
                    .foregroundColor(selected ? Color.accentColor : inactiveTint)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selected {
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color.primary.opacity(0.09))
                                .matchedGeometryEffect(id: "activeTabPill", in: tabPillNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(shortcutKey, modifiers: .command)
            }
        }
        .padding(4)
        .liquidGlassCapsule(interactive: true)
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    ChroxyIconView(size: 28)
                    Text("Chroxy")
                        .font(.title2.bold())
                    Button {
                        vm.checkForUpdates(silent: false)
                    } label: {
                        Text(vm.isCheckingUpdate ? "..." : "v\(MacVPNConst.appVersion)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.top, 4)
                    }
                    .buttonStyle(.plain)
                    .help("Проверить обновления Chroxy на GitHub")
                    .disabled(vm.isCheckingUpdate)
                    HStack(spacing: 5) {
                        StatusIconView(state: vm.overallState, size: 12)
                        Text(vm.overallTitle)
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(badgeBg(vm.overallState))
                    .overlay(
                        Capsule().stroke(
                            dotColor(vm.overallState).opacity(
                                colorSchemeContrast == .increased ? 0.65 : (colorScheme == .dark ? 0.35 : 0.25)
                            ),
                            lineWidth: colorSchemeContrast == .increased ? 1.2 : 0.7
                        )
                    )
                    .clipShape(Capsule())
                    .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 10)
                GlassGroup(spacing: 6) {
                    HStack(spacing: 6) {
                        if vm.activeGlobalVpn {
                            Button("Весь трафик: ВКЛ") {
                                vm.runAdminAction(["toggle-global"], label: "Переключаем режим трафика...")
                            }
                            .glassButton(prominent: true, compact: true)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(vm.isBusy || !vm.isInstalled)
                        } else {
                            Button("Весь трафик") {
                                vm.runAdminAction(["toggle-global"], label: "Переключаем режим трафика...")
                            }
                            .glassButton(compact: true)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(vm.isBusy || !vm.isInstalled)
                        }

                        Button(vm.isPaused ? "Включить" : "Пауза") {
                            vm.runAdminAction(["toggle"], label: "Переключаем Chroxy...", switchToCheck: true)
                        }
                        .glassButton(compact: true)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(vm.isBusy || !vm.isInstalled)

                        Button("Обновить") {
                            vm.runAdminAction(["update"], label: "Обновляем подписку и списки...", switchToCheck: true)
                        }
                        .glassButton(compact: true)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(vm.isBusy || !vm.isInstalled)

                        InfoHintButton(key: "header_controls", activeKey: $vm.activeHintKey)
                    }
                }
            }
            Text(vm.overallSub)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }


    private var footerView: some View {
        HStack {
            Text(vm.progressLabel)
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer()
            if vm.isBusy {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    func dotColor(_ st: String) -> Color {
        switch st {
        case "ok": return .green
        case "warn": return .orange
        case "err": return .red
        default: return Color.gray.opacity(0.6)
        }
    }

    func badgeBg(_ st: String) -> Color {
        switch st {
        case "ok": return Color.green.opacity(0.15)
        case "warn": return Color.orange.opacity(0.15)
        case "err": return Color.red.opacity(0.15)
        default: return Color.gray.opacity(0.15)
        }
    }
}
