import SwiftUI
import ChroxyShared

extension ContentView {
    var listsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(
                "РФ, банки, заблокированные сайты, YouTube, Telegram, Meta, Discord, X, TikTok, Spotify и ИИ настроены автоматически. Здесь можно добавить сайты, программы или проверить маршрут."
            )
            .font(.subheadline)
            .foregroundColor(.secondary)

            HStack(spacing: 6) {
                TextField("Домен или имя программы", text: $vm.customDomainInput)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Домен или имя программы")
                    .disabled(vm.isBusy)
                    .onSubmit { vm.addCustomEntry() }

                Picker("Список маршрутизации", selection: $vm.selectedListKey) {
                    ForEach(UserListKey.allCases) { k in
                        Text(k.title).tag(k)
                    }
                }
                .labelsHidden()
                .frame(width: 165)
                .disabled(vm.isBusy)
                .onChange(of: vm.selectedListKey) { _ in
                    vm.routeResult = nil
                    vm.refreshListItems()
                }
                InfoHintButton(key: "lists_routing", activeKey: $vm.activeHintKey)

                Button("Добавить") { vm.addCustomEntry() }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.isBusy)

                Button("Проверить") { vm.testDomainRoute() }
                    .buttonStyle(.bordered)
                    .disabled(vm.isBusy || vm.selectedListKey == .apps)
                InfoHintButton(key: "route_test", activeKey: $vm.activeHintKey)
            }

            if let rr = vm.routeResult {
                let bannerColor = routeBannerColor(rr.kind)
                HStack(spacing: 8) {
                    Image(systemName: routeBannerIcon(rr.kind))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(bannerColor)
                        .accessibilityHidden(true)
                    Text("\(rr.domain) -> \(rr.title) · правило: \(rr.rule) · \(rr.dns)")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(bannerColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            bannerColor.opacity(colorSchemeContrast == .increased ? 0.55 : 0.22),
                            lineWidth: colorSchemeContrast == .increased ? 1.2 : 0.8
                        )
                )
            }

            List(vm.listItems, id: \.self, selection: $vm.selectedListItem) { item in
                Text(item).font(.system(.callout, design: .monospaced))
            }
            .scrollContentBackground(.hidden)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(colorSchemeContrast == .increased ? 0.28 : 0.10), lineWidth: 0.8)
            )
            .overlay {
                if vm.listItems.isEmpty {
                    Text("Список пуст — добавьте домен или программу выше")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .allowsHitTesting(false)
                }
            }
            .disabled(vm.isBusy)

            HStack {
                Button("Удалить выбранный") { vm.removeSelectedEntry() }
                    .buttonStyle(.bordered)
                    .disabled(vm.isBusy || vm.selectedListItem == nil)
                Spacer()
                Button("Шаблон коллеге") { vm.exportProfileDialog(asTemplate: true) }
                    .buttonStyle(.bordered)
                    .help("Сохранить настройки и списки для коллеги без ссылки подписки, паролей и личных узлов")
                    .disabled(vm.isBusy)
                InfoHintButton(key: "profile_template", activeKey: $vm.activeHintKey)
                Button("Экспорт") { vm.exportProfileDialog() }
                    .buttonStyle(.bordered)
                    .disabled(vm.isBusy)
                Button("Импорт") { vm.importProfileDialog() }
                    .buttonStyle(.bordered)
                    .disabled(vm.isBusy)
                Button("Открыть папку") {
                    let path = FileManager.default.fileExists(atPath: MacVPNConst.listsDir) ? MacVPNConst.listsDir : PrivilegeRunner.bundledListsDir
                    _ = MacVPNHelpers.runCommand("/usr/bin/open", args: [path], timeoutSec: 3)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .contentCard(cornerRadius: 16)
    }

    var checkTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button("Проверить всё") { vm.runCheck(syncForm: false) }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut("r", modifiers: .command)
                            .disabled(vm.isBusy || !vm.isInstalled)
                        InfoHintButton(key: "check_all", activeKey: $vm.activeHintKey)
                        Button("Перезапустить") {
                            vm.runAdminAction(["restart"], label: "Перезапускаем туннели и очищаем DNS...")
                        }
                        .buttonStyle(.bordered)
                        .disabled(vm.isBusy || !vm.isInstalled)
                        InfoHintButton(key: "restart_all", activeKey: $vm.activeHintKey)
                        Spacer()
                        Button("Отчёт для помощи") { vm.exportDiagReport() }
                            .buttonStyle(.bordered)
                            .disabled(vm.isBusy)
                        InfoHintButton(key: "diag_report", activeKey: $vm.activeHintKey)
                        Button("Логи") {
                            if FileManager.default.fileExists(atPath: MacVPNConst.logsDir) {
                                _ = MacVPNHelpers.runCommand("/usr/bin/open", args: [MacVPNConst.logsDir], timeoutSec: 3)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(!FileManager.default.fileExists(atPath: MacVPNConst.logsDir))
                    }

                    if !vm.vpnNodes.isEmpty {
                        HStack(spacing: 6) {
                            Text("Активный узел")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .frame(width: 118, alignment: .leading)
                            Picker("Активный узел VPN", selection: $vm.selectedVpnTag) {
                                ForEach(vm.vpnNodes, id: \.tag) { n in
                                    Text(n.label).tag(n.tag)
                                }
                            }
                            .labelsHidden()
                            .disabled(vm.isBusy)
                            Button("Переключить") { vm.switchNode(group: "VPN", tag: vm.selectedVpnTag) }
                                .buttonStyle(.bordered)
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(vm.isBusy)
                            Button("Пинг") { vm.pingNodes(group: "VPN") }
                                .buttonStyle(.bordered)
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(vm.isBusy)
                            InfoHintButton(key: "node_switch", activeKey: $vm.activeHintKey)
                        }
                    }

                    if let curGrp = vm.aiGroups.first(where: { $0.group_tag == vm.selectedAiGroupKey }) ?? vm.aiGroups.first,
                        !curGrp.nodes.isEmpty
                    {
                        HStack(spacing: 6) {
                            Picker("Группа ИИ-сервиса", selection: $vm.selectedAiGroupKey) {
                                ForEach(vm.aiGroups, id: \.group_tag) { g in
                                    Text(g.label).tag(g.group_tag)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 145)
                            .disabled(vm.isBusy || vm.aiGroups.count <= 1)

                            Picker("Активный узел ИИ", selection: vm.bindingAiGroupSelection(curGrp.group_tag)) {
                                ForEach(curGrp.nodes, id: \.tag) { n in
                                    Text(n.label).tag(n.tag)
                                }
                            }
                            .labelsHidden()
                            .disabled(vm.isBusy)

                            Button("Переключить") {
                                let sel = vm.selectedAiGroupTag[curGrp.group_tag] ?? curGrp.active_tag
                                vm.switchNode(group: curGrp.group_tag, tag: sel)
                            }
                            .buttonStyle(.bordered)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(vm.isBusy)

                            Button("Пинг") { vm.pingNodes(group: curGrp.group_tag) }
                                .buttonStyle(.bordered)
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(vm.isBusy)

                            Button("Авто") { vm.pickCleanAiNode(service: curGrp.id) }
                                .buttonStyle(.bordered)
                                .fixedSize(horizontal: true, vertical: false)
                                .help("Подобрать чистый узел подписки для \(curGrp.label)")
                                .disabled(vm.isBusy)
                            InfoHintButton(key: "ai_clean_pick", activeKey: $vm.activeHintKey)
                        }
                    }

                    if vm.aiGroups.isEmpty && !vm.aiNodes.isEmpty {
                        HStack(spacing: 6) {
                            Text("ИИ-узел")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .frame(width: 118, alignment: .leading)
                            Picker("ИИ-узел", selection: $vm.selectedAiTag) {
                                ForEach(vm.aiNodes, id: \.tag) { n in
                                    Text(n.label).tag(n.tag)
                                }
                            }
                            .labelsHidden()
                            .disabled(vm.isBusy)
                            Button("Переключить") { vm.switchNode(group: "AI", tag: vm.selectedAiTag) }
                                .buttonStyle(.bordered)
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(vm.isBusy)
                            Button("Пинг") { vm.pingNodes(group: "AI") }
                                .buttonStyle(.bordered)
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(vm.isBusy)
                        }
                    }

                    Divider()

                    let titles = ["Служба и узел", "Прямой канал (РФ)", "Через VPN", "Рабочий VPN", "Внутренний сайт", "ИИ-трафик и защита", "Сеть и DNS"]
                    let rowCount = min(titles.count, vm.checks.count)
                    ForEach(0..<rowCount, id: \.self) { i in
                        let c = vm.checks[i]
                        HStack(alignment: .top, spacing: 9) {
                            StatusIconView(state: c.state, size: 13)
                                .padding(.top, 1)
                            Text(titles[i])
                                .font(.callout.weight(.semibold))
                                .frame(width: 155, alignment: .leading)
                            Text(c.text)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if i < rowCount - 1 {
                            Divider()
                        }
                    }

                    if vm.checks.count >= 6, let aiHint = vm.checks[5].hint, !aiHint.isEmpty {
                        let failedAi = vm.checks[5].action_tags ?? ["gemini"]
                        let hintColor = colorScheme == .dark ? Color.orange.opacity(0.95) : Color(red: 0.57, green: 0.25, blue: 0.05)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.subheadline)
                                    .foregroundColor(.orange)
                                    .accessibilityHidden(true)
                                Text(aiHint)
                                    .font(.caption)
                                    .foregroundColor(hintColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if vm.isInstalled {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Button("Подобрать для всех ИИ") {
                                            vm.autoPickAllAiNodes()
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                        .disabled(vm.isBusy)

                                        if failedAi.contains("gemini") {
                                            Button("Google") { vm.pickCleanAiNode(service: "gemini") }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .disabled(vm.isBusy)
                                        }
                                        if failedAi.contains("claude") {
                                            Button("Claude") { vm.pickCleanAiNode(service: "claude") }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .disabled(vm.isBusy)
                                        }
                                        if failedAi.contains("chatgpt") {
                                            Button("ChatGPT") { vm.pickCleanAiNode(service: "chatgpt") }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .disabled(vm.isBusy)
                                        }
                                    }
                                    if failedAi.contains("cursor") || failedAi.contains("perplexity") {
                                        HStack(spacing: 8) {
                                            if failedAi.contains("cursor") {
                                                Button("Cursor") { vm.pickCleanAiNode(service: "cursor") }
                                                    .buttonStyle(.bordered)
                                                    .controlSize(.small)
                                                    .disabled(vm.isBusy)
                                            }
                                            if failedAi.contains("perplexity") {
                                                Button("Perplexity") { vm.pickCleanAiNode(service: "perplexity") }
                                                    .buttonStyle(.bordered)
                                                    .controlSize(.small)
                                                    .disabled(vm.isBusy)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(
                            Color.orange.opacity(colorScheme == .dark ? 0.16 : 0.11),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(
                                    Color.orange.opacity(colorSchemeContrast == .increased ? 0.65 : 0.28),
                                    lineWidth: colorSchemeContrast == .increased ? 1.2 : 0.75
                                )
                        )
                    }

                    if vm.checks.count >= 7, let hint = vm.checks[6].hint, !hint.isEmpty {
                        let hintColor = colorScheme == .dark ? Color.orange.opacity(0.95) : Color(red: 0.57, green: 0.25, blue: 0.05)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.subheadline)
                                    .foregroundColor(.orange)
                                    .accessibilityHidden(true)
                                Text("Как исправить:\n\(hint)")
                                    .font(.caption)
                                    .foregroundColor(hintColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if let tags = vm.checks[6].action_tags, !tags.isEmpty {
                                HStack(spacing: 8) {
                                    if tags.contains("network") {
                                        Button("Открыть настройки Сети") { vm.openSystemSettings("network") }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                    }
                                    if tags.contains("icloud") {
                                        Button("Открыть настройки iCloud") { vm.openSystemSettings("icloud") }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(
                            Color.orange.opacity(colorScheme == .dark ? 0.16 : 0.11),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(
                                    Color.orange.opacity(colorSchemeContrast == .increased ? 0.65 : 0.28),
                                    lineWidth: colorSchemeContrast == .increased ? 1.2 : 0.75
                                )
                        )
                    }
                }
                .padding(16)
                .contentCard(cornerRadius: 16)

                DisclosureGroup("Журнал операций", isExpanded: $vm.logExpanded) {
                    TextEditor(text: .constant(vm.logText))
                        .font(.system(.caption, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 110)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(colorSchemeContrast == .increased ? 0.28 : 0.10), lineWidth: 0.8)
                        )
                }
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentCard(cornerRadius: 14)
            }
            .padding(.bottom, 8)
        }
    }

    private func routeBannerColor(_ kind: String) -> Color {
        switch kind {
        case "vpn": return .blue
        case "ai": return .purple
        case "work", "work-vpn": return .orange
        case "reject": return .red
        default: return .green
        }
    }

    private func routeBannerIcon(_ kind: String) -> String {
        switch kind {
        case "vpn": return "globe"
        case "ai": return "sparkles"
        case "work", "work-vpn": return "building.2"
        case "reject": return "hand.raised.fill"
        default: return "arrow.right.circle.fill"
        }
    }
}
