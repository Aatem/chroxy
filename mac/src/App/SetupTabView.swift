import SwiftUI
import AppKit
import ChroxyShared

extension ContentView {
    var setupTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        HStack(spacing: 4) {
                            Text("Подписка VPN")
                                .font(.headline)
                                .foregroundColor(.primary)
                            InfoHintButton(key: "subscription", activeKey: $vm.activeHintKey)
                        }
                        Spacer(minLength: 8)
                        Text("Нет подписки? Оформите в BulbaVPN")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 6) {
                        TextField(vm.hasSavedSub ? "Сохранена (вставьте новую при смене)" : "https://...", text: $vm.subUrl)
                            .id("sub-\(vm.pasteRev)")
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Ссылка подписки VPN")
                            .disabled(vm.isBusy)
                            .onChange(of: vm.subUrl) { newVal in
                                let s = AppViewModel.stripNewlines(newVal)
                                if s != newVal { vm.subUrl = s }
                            }
                        Button("Вставить") {
                            vm.pasteClipboard(into: \.subUrl)
                        }
                        .buttonStyle(.bordered)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(vm.isBusy)

                        Button {
                            if let url = URL(string: MacVPNConst.subscriptionReferralUrl) {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                BulbaLogoView(size: 16)
                                Text("BulbaVPN")
                            }
                        }
                        .buttonStyle(.bordered)
                        .fixedSize(horizontal: true, vertical: false)
                        .help("Оформить или открыть подписку BulbaVPN в Telegram")
                        .disabled(vm.isBusy)
                    }
                    let trimmedSub = vm.subUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedSub.isEmpty {
                        let validSub = (trimmedSub.hasPrefix("http://") || trimmedSub.hasPrefix("https://")) && !trimmedSub.contains(" ")
                        HStack(spacing: 5) {
                            Image(systemName: validSub ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.caption)
                            Text(validSub ? "Ссылка вставлена" : "Ссылка должна начинаться с https:// или http:// без пробелов")
                                .font(.caption)
                        }
                        .foregroundColor(validSub ? .green : .orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .contentCard(cornerRadius: 16)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        Toggle("Дополнительный IKEv2 VPN", isOn: $vm.workEnabled)
                            .font(.headline)
                            .disabled(vm.isBusy)
                        InfoHintButton(key: "work_vpn", activeKey: $vm.activeHintKey)
                    }

                    if vm.workEnabled {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Логин")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    HStack(spacing: 4) {
                                        TextField("Логин", text: $vm.workUser)
                                            .id("user-\(vm.pasteRev)")
                                            .textFieldStyle(.roundedBorder)
                                            .accessibilityLabel("Логин рабочего VPN")
                                            .disabled(vm.isBusy)
                                            .onChange(of: vm.workUser) { newVal in
                                                let s = AppViewModel.stripNewlines(newVal)
                                                if s != newVal { vm.workUser = s }
                                            }
                                        Button {
                                            vm.pasteClipboard(into: \.workUser)
                                        } label: {
                                            Image(systemName: "doc.on.clipboard")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .accessibilityLabel("Вставить логин")
                                        .help("Вставить логин")
                                        .disabled(vm.isBusy)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(vm.hasSavedPass ? "Пароль (сохранён)" : "Пароль")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    HStack(spacing: 4) {
                                        Group {
                                            if vm.showWorkPass {
                                                TextField("Пароль", text: $vm.workPass)
                                            } else {
                                                SecureField("Пароль", text: $vm.workPass)
                                            }
                                        }
                                        .id("pass-\(vm.pasteRev)-\(vm.showWorkPass)")
                                        .textFieldStyle(.roundedBorder)
                                        .accessibilityLabel("Пароль рабочего VPN")
                                        .disabled(vm.isBusy)
                                        .onChange(of: vm.workPass) { newVal in
                                            let s = AppViewModel.stripNewlines(newVal)
                                            if s != newVal { vm.workPass = s }
                                        }

                                        Button {
                                            vm.showWorkPass.toggle()
                                        } label: {
                                            Image(systemName: vm.showWorkPass ? "eye.slash" : "eye")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .accessibilityLabel(vm.showWorkPass ? "Скрыть пароль" : "Показать пароль")
                                        .help(vm.showWorkPass ? "Скрыть пароль" : "Показать пароль")
                                        .disabled(vm.isBusy)

                                        Button {
                                            vm.pasteClipboard(into: \.workPass)
                                        } label: {
                                            Image(systemName: "doc.on.clipboard")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .accessibilityLabel("Вставить пароль")
                                        .help("Вставить пароль")
                                        .disabled(vm.isBusy)
                                    }
                                }
                            }

                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Подсеть (CIDR)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    TextField("10.10.0.0/16", text: $vm.workSubnet)
                                        .textFieldStyle(.roundedBorder)
                                        .accessibilityLabel("Подсеть дополнительного VPN в формате CIDR")
                                        .disabled(vm.isBusy)
                                        .onChange(of: vm.workSubnet) { newVal in
                                            let s = AppViewModel.stripNewlines(newVal)
                                            if s != newVal { vm.workSubnet = s }
                                        }
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Проверочный хост (опц.)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    TextField("intranet.example.com", text: $vm.workCheckHost)
                                        .textFieldStyle(.roundedBorder)
                                        .accessibilityLabel("Проверочный хост дополнительного VPN")
                                        .disabled(vm.isBusy)
                                        .onChange(of: vm.workCheckHost) { newVal in
                                            let s = AppViewModel.stripNewlines(newVal)
                                            if s != newVal { vm.workCheckHost = s }
                                        }
                                }
                            }

                            HStack(spacing: 4) {
                                Toggle("Автоподбор сервера из пула", isOn: $vm.workAutoHost)
                                    .font(.callout)
                                    .disabled(vm.isBusy)
                                    .onChange(of: vm.workAutoHost) { _ in
                                        vm.workHostInfo = ""
                                    }
                                InfoHintButton(key: "work_auto_host", activeKey: $vm.activeHintKey)
                            }

                            if vm.workAutoHost {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Пул серверов (через запятую)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    TextField("vpn1.example.com, vpn2.example.com", text: $vm.workPoolText)
                                        .textFieldStyle(.roundedBorder)
                                        .accessibilityLabel("Пул серверов IKEv2")
                                        .disabled(vm.isBusy)
                                        .onChange(of: vm.workPoolText) { newVal in
                                            let s = AppViewModel.stripNewlines(newVal)
                                            if s != newVal { vm.workPoolText = s }
                                        }
                                }
                            }

                            Text(vm.workAutoHost ? "Текущий сервер (подбирается автоматически)" : "Адрес сервера (домен или IP)")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            HStack(spacing: 8) {
                                if vm.workAutoHost {
                                    TextField("vpn.example.com", text: $vm.workHost)
                                        .id("workhost-auto-\(vm.workHost)")
                                        .textFieldStyle(.roundedBorder)
                                        .accessibilityLabel("Адрес сервера дополнительного VPN")
                                        .disabled(true)
                                } else {
                                    TextField("vpn.example.com", text: $vm.workHost)
                                        .textFieldStyle(.roundedBorder)
                                        .accessibilityLabel("Адрес сервера дополнительного VPN")
                                        .disabled(vm.isBusy)
                                }
                                Button("Подобрать") { vm.pickBestWorkHost() }
                                    .buttonStyle(.bordered)
                                    .disabled(vm.isBusy)
                            }

                            if !vm.workHostInfo.isEmpty {
                                Text(vm.workHostInfo)
                                    .font(.caption)
                                    .foregroundColor(vm.workHostInfoIsOk ? .green : .orange)
                            }
                        }
                    }

                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .contentCard(cornerRadius: 16)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        Toggle("Отдельные стабильные узлы для ИИ", isOn: $vm.aiDedicated)
                            .font(.headline)
                            .disabled(vm.isBusy)
                            .onChange(of: vm.aiDedicated) { enabled in
                                if enabled {
                                    vm.loadSubNodes(silent: true)
                                }
                            }
                        InfoHintButton(key: "ai_dedicated", activeKey: $vm.activeHintKey)
                    }

                    if vm.aiDedicated {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text("Выберите узел из подписки или вставьте свою ссылку (vless://, trojan://, ss://, hy2://)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if !vm.loadedSubNodes.isEmpty {
                                    Text("Узлов: \(vm.loadedSubNodes.count)")
                                        .font(.caption.weight(.medium))
                                        .foregroundColor(.secondary)
                                }
                                Button(vm.isLoadingSubNodes ? "Загрузка..." : "Загрузить узлы") {
                                    vm.loadSubNodes(silent: false)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(vm.isBusy || vm.isLoadingSubNodes)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text("Все ИИ")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                    Spacer(minLength: 4)
                                    HStack(spacing: 2) {
                                        Toggle("Автоузел", isOn: vm.bindingAllAiAuto())
                                            .font(.caption.weight(.medium))
                                            .disabled(vm.isBusy)
                                        InfoHintButton(key: "ai_auto", activeKey: $vm.activeHintKey)
                                    }
                                    .frame(width: 104, alignment: .leading)
                                    HStack(spacing: 2) {
                                        Toggle("Kill-Switch", isOn: vm.bindingGlobalAiKillSwitch())
                                            .font(.caption.weight(.medium))
                                            .help("Включить или выключить Kill-Switch для всех ИИ-сервисов")
                                            .disabled(vm.isBusy)
                                        InfoHintButton(key: "ai_killswitch", activeKey: $vm.activeHintKey)
                                    }
                                    .frame(width: 110, alignment: .leading)
                                }
                                .padding(.bottom, 2)

                                Divider().opacity(0.65)

                                ForEach(Array(MacVPNConst.aiServices.enumerated()), id: \.element.id) { idx, svc in
                                    let isAuto = vm.aiServiceAuto[svc.id] ?? true
                                    let hasSavedLink = vm.aiServiceSavedLink[svc.id] ?? false
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 8) {
                                            Text(svc.label)
                                                .font(.callout.weight(.semibold))
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Toggle("Автоузел", isOn: vm.bindingAiAuto(svc.id))
                                                .font(.caption)
                                                .frame(width: 104, alignment: .leading)
                                                .disabled(vm.isBusy)
                                            Toggle("Kill-Switch", isOn: vm.bindingAiKillSwitch(svc.id))
                                                .font(.caption)
                                                .frame(width: 110, alignment: .leading)
                                                .help("Блокировать \(svc.label) при падении или обходе туннеля")
                                                .disabled(vm.isBusy)
                                        }
                                        if !isAuto {
                                            HStack(spacing: 6) {
                                                TextField(
                                                    hasSavedLink ? "Сохранённая ссылка (вставьте новую при смене)" : "Название узла или ссылка",
                                                    text: vm.bindingAiNode(svc.id)
                                                )
                                                .id("ai-\(svc.id)-\(vm.pasteRev)")
                                                .textFieldStyle(.roundedBorder)
                                                .accessibilityLabel("Узел для \(svc.label)")
                                                .disabled(vm.isBusy)

                                                if !vm.loadedSubNodeEntries.isEmpty {
                                                    Menu("Выбрать") {
                                                        ForEach(vm.loadedSubNodeEntries, id: \.tag) { entry in
                                                            let title = entry.delay_ms.map { "\(entry.tag) · \($0) мс" } ?? entry.tag
                                                            Button(title) { vm.selectAiNode(svc.id, tag: entry.tag) }
                                                        }
                                                    }
                                                    .menuStyle(.button)
                                                    .controlSize(.small)
                                                    .fixedSize(horizontal: true, vertical: false)
                                                    .disabled(vm.isBusy)
                                                } else {
                                                    Button(vm.isLoadingSubNodes ? "Загрузка..." : "Выбрать") {
                                                        vm.loadSubNodes(silent: false)
                                                    }
                                                    .buttonStyle(.bordered)
                                                    .controlSize(.small)
                                                    .fixedSize(horizontal: true, vertical: false)
                                                    .help("Загрузить узлы из подписки для выбора")
                                                    .disabled(vm.isBusy || vm.isLoadingSubNodes)
                                                }

                                                Button {
                                                    vm.pasteClipboardForAi(svc.id)
                                                } label: {
                                                    Image(systemName: "doc.on.clipboard")
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .accessibilityLabel("Вставить узел или ссылку для \(svc.label)")
                                                .help("Вставить узел или ссылку для \(svc.label)")
                                                .disabled(vm.isBusy)
                                            }
                                        }
                                    }
                                    if idx < MacVPNConst.aiServices.count - 1 {
                                        Divider().opacity(0.45)
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.7))
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        if !vm.aiDedicated {
                            HStack(spacing: 4) {
                                Toggle("Блокировать все ИИ при падении или обходе узла (Kill-Switch)", isOn: vm.bindingGlobalAiKillSwitch())
                                InfoHintButton(key: "ai_killswitch", activeKey: $vm.activeHintKey)
                            }
                        }
                        HStack(spacing: 4) {
                            Toggle("Показывать значок состояния в строке меню (возле часов)", isOn: $vm.trayEnabled)
                            InfoHintButton(key: "tray_icon", activeKey: $vm.activeHintKey)
                        }
                        HStack(spacing: 4) {
                            Toggle("Блокировать рекламу в браузере и приложениях (ads.srs)", isOn: $vm.adsBlock)
                            InfoHintButton(key: "ads_block", activeKey: $vm.activeHintKey)
                        }
                        HStack(spacing: 4) {
                            Toggle("Весь трафик через VPN (кроме локальной сети и рабочего VPN)", isOn: $vm.globalVpnMode)
                            InfoHintButton(key: "global_vpn", activeKey: $vm.activeHintKey)
                        }
                    }
                    .font(.callout)
                    .disabled(vm.isBusy)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .contentCard(cornerRadius: 16)

                GlassGroup(spacing: 10) {
                    HStack {
                        Button(vm.isInstalled ? "Сохранить и применить" : "Установить и запустить") {
                            vm.installOrSave()
                        }
                        .glassButton(prominent: true)
                        .disabled(vm.isBusy)

                        Spacer()

                        Button(role: .destructive) {
                            vm.showUninstallConfirm = true
                        } label: {
                            Label("Удалить конфигурацию", systemImage: "trash")
                        }
                        .glassButton(tint: .red)
                        .disabled(vm.isBusy || !vm.isInstalled)
                    }
                }
                .padding(.top, 2)
            }
            .padding(.bottom, 8)
        }
    }
}
