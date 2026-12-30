package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"chroxy-core/internal/aidns"
	"chroxy-core/internal/aiprobe"
	"chroxy-core/internal/config"
	"chroxy-core/internal/diag"
	"chroxy-core/internal/humanize"
	"chroxy-core/internal/ike"
	"chroxy-core/internal/nodes"
	"chroxy-core/internal/profile"
	"chroxy-core/internal/route"
	"chroxy-core/internal/spec"
	"chroxy-core/internal/subload"
	"chroxy-core/internal/subparse"
	"chroxy-core/internal/update"
)

func main() {
	os.Exit(run(os.Args[1:], os.Stdin, os.Stdout, os.Stderr))
}

func run(args []string, stdin io.Reader, stdout, stderr io.Writer) int {
	s, err := spec.Load(embeddedSpecJSON)
	if err != nil {
		fmt.Fprintf(stderr, "ошибка загрузки встроенного spec.json: %v\n", err)
		return 1
	}

	if len(args) == 0 {
		printUsage(stderr, s)
		return 2
	}

	cmd := strings.ToLower(strings.TrimSpace(args[0]))
	subArgs := args[1:]

	var runErr error
	switch cmd {
	case "-h", "--help", "help":
		printUsage(stdout, s)
		return 0
	case "version":
		runErr = cmdVersion(s, stdout)
	case "parse-sub":
		runErr = cmdParseSub(s, subArgs, stdin, stdout, stderr)
	case "load-sub":
		runErr = cmdLoadSub(s, subArgs, stdout, stderr)
	case "build-config":
		runErr = cmdBuildConfig(s, subArgs, stdin, stdout, stderr)
	case "filter-top-nodes":
		runErr = cmdFilterTopNodes(s, subArgs, stdin, stdout, stderr)
	case "clash-groups":
		runErr = cmdClashGroups(s, subArgs, stdin, stdout, stderr)
	case "sanitize-diag":
		runErr = cmdSanitizeDiag(subArgs, stdin, stdout, stderr)
	case "ai-dns":
		runErr = cmdAiDns(subArgs, stderr)
	case "pick-work":
		runErr = cmdPickWork(s, subArgs, stdout, stderr)
	case "probe-ai":
		runErr = cmdProbeAI(s, subArgs, stdout, stderr)
	case "auto-pick-ai":
		runErr = cmdAutoPickAI(s, subArgs, stdout, stderr)
	case "route-test":
		runErr = cmdRouteTest(s, subArgs, stdout, stderr)
	case "humanize-error":
		runErr = cmdHumanizeError(subArgs, stdin, stdout, stderr)
	case "profile-normalize":
		runErr = cmdProfileNormalize(s, subArgs, stdin, stdout, stderr)
	case "check-update":
		runErr = cmdCheckUpdate(s, subArgs, stdout, stderr)
	default:
		fmt.Fprintf(stderr, "неизвестная подкоманда: %s\n", cmd)
		printUsage(stderr, s)
		return 2
	}

	if runErr != nil {
		if errors.Is(runErr, flag.ErrHelp) {
			return 0
		}
		fmt.Fprintf(stderr, "%s\n", runErr.Error())
		return 1
	}
	return 0
}

func printUsage(w io.Writer, s *spec.Spec) {
	fmt.Fprintf(w, "%s core CLI v%s (sing-box %s)\n\n", s.AppName, s.AppVersion, s.SingBoxVersion)
	fmt.Fprintln(w, "Подкоманды:")
	fmt.Fprintln(w, "  version              Вывести версию приложения и sing-box")
	fmt.Fprintln(w, "  parse-sub            Разобрать подписку (URI / base64 / Clash YAML)")
	fmt.Fprintln(w, "  load-sub             Скачать подписку (с UA-фолбэком, кэшем и TCP RTT пингом)")
	fmt.Fprintln(w, "  build-config         Собрать конфиг sing-box 1.14.12 для macOS/Windows")
	fmt.Fprintln(w, "  filter-top-nodes     Отфильтровать и выбрать топ-N быстрых узлов")
	fmt.Fprintln(w, "  clash-groups         Разобрать группы /proxies (VPN, AI, 5 ИИ-селекторов)")
	fmt.Fprintln(w, "  sanitize-diag        Обезличить диагностические логи (URI, Bearer, URL)")
	fmt.Fprintln(w, "  ai-dns               Запустить локальный DNS-прокси Kill-Switch (UDP+TCP)")
	fmt.Fprintln(w, "  pick-work            Выбрать ближайший рабочий IKEv2-шлюз (UDP:500)")
	fmt.Fprintln(w, "  probe-ai             Проверить доступность ИИ-сервисов без геоблока")
	fmt.Fprintln(w, "  auto-pick-ai         Автоматически подобрать чистый узел для ИИ через Clash API")
	fmt.Fprintln(w, "  route-test           Определить маршрут домена (direct / work-vpn / work / ai / vpn)")
	fmt.Fprintln(w, "  humanize-error       Преобразовать техническую ошибку в понятное сообщение")
	fmt.Fprintln(w, "  profile-normalize    Нормализовать профиль JSON (или создать шаблон без секретов)")
	fmt.Fprintln(w, "  check-update         Проверить наличие новой версии на GitHub Releases")
}

func writeJSON(w io.Writer, v any) error {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	if err := enc.Encode(v); err != nil {
		return err
	}
	_, err := w.Write(buf.Bytes())
	return err
}

func readInput(path string, stdin io.Reader) ([]byte, error) {
	if p := strings.TrimSpace(path); p != "" && p != "-" {
		data, err := os.ReadFile(p)
		if err != nil {
			return nil, fmt.Errorf("не удалось прочитать файл %s: %w", p, err)
		}
		return data, nil
	}
	if stdin == nil {
		return nil, nil
	}
	data, err := io.ReadAll(stdin)
	if err != nil {
		return nil, fmt.Errorf("ошибка чтения stdin: %w", err)
	}
	return data, nil
}

func writeFileAtomic(dst string, data []byte, perm os.FileMode) (bool, error) {
	if old, err := os.ReadFile(dst); err == nil && bytes.Equal(old, data) {
		return false, nil
	}
	dir := filepath.Dir(dst)
	if dir != "" && dir != "." {
		if err := os.MkdirAll(dir, 0o750); err != nil {
			return false, err
		}
	}
	tmp, err := os.CreateTemp(dir, ".chroxy-core-*.tmp")
	if err != nil {
		return false, err
	}
	tmpPath := tmp.Name()
	defer func() { _ = os.Remove(tmpPath) }()
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		return false, err
	}
	if err := tmp.Chmod(perm); err != nil {
		_ = tmp.Close()
		return false, err
	}
	if err := tmp.Close(); err != nil {
		return false, err
	}
	if err := os.Rename(tmpPath, dst); err != nil {
		return false, err
	}
	return true, nil
}

func splitCommaList(raw string) []string {
	if strings.TrimSpace(raw) == "" {
		return nil
	}
	var out []string
	for _, p := range strings.Split(raw, ",") {
		if t := strings.TrimSpace(p); t != "" {
			out = append(out, t)
		}
	}
	return out
}

func cmdVersion(s *spec.Spec, stdout io.Writer) error {
	return writeJSON(stdout, map[string]string{
		"app_name":         s.AppName,
		"app_version":      s.AppVersion,
		"sing_box_version": s.SingBoxVersion,
	})
}

func cmdParseSub(s *spec.Spec, args []string, stdin io.Reader, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("parse-sub", flag.ContinueOnError)
	fs.SetOutput(stderr)
	filePath := fs.String("file", "", "путь к файлу подписки (по умолчанию stdin)")
	inPath := fs.String("in", "", "алиас для --file")
	excludeRegex := fs.String("exclude-regex", "", "regex для исключения узлов из filtered_outbounds")
	includeRegex := fs.String("include-regex", "", "regex для включения узлов в filtered_outbounds")
	if err := fs.Parse(args); err != nil {
		return err
	}

	excludeExplicit := false
	fs.Visit(func(f *flag.Flag) {
		if f.Name == "exclude-regex" {
			excludeExplicit = true
		}
	})

	src := *filePath
	if src == "" {
		src = *inPath
	}
	raw, err := readInput(src, stdin)
	if err != nil {
		return err
	}

	res, err := subparse.ParseSubscription(s, string(raw), subparse.ParseOptions{
		IncludeRegex:     *includeRegex,
		ExcludeRegex:     *excludeRegex,
		UseDefaultFilter: !excludeExplicit,
	})
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}

func cmdBuildConfig(s *spec.Spec, args []string, stdin io.Reader, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("build-config", flag.ContinueOnError)
	fs.SetOutput(stderr)
	inPath := fs.String("in", "", "путь к входному JSON (по умолчанию stdin)")
	outPath := fs.String("out", "", "путь для сохранения sing-box.json")
	withMeta := fs.Bool("meta", false, "вернуть {config, summary} в stdout вместо голого конфига")
	if err := fs.Parse(args); err != nil {
		return err
	}

	raw, err := readInput(*inPath, stdin)
	if err != nil {
		return err
	}
	raw = bytes.TrimPrefix(raw, []byte("\xef\xbb\xbf"))
	if len(bytes.TrimSpace(raw)) == 0 {
		return fmt.Errorf("пустой входной JSON для build-config")
	}

	var req config.BuildRequest
	if err := json.Unmarshal(raw, &req); err != nil {
		return fmt.Errorf("некорректный входной JSON build-config: %w", err)
	}

	built, err := config.Build(context.Background(), s, req)
	if err != nil {
		return err
	}

	if dst := strings.TrimSpace(*outPath); dst != "" {
		var buf bytes.Buffer
		enc := json.NewEncoder(&buf)
		enc.SetEscapeHTML(false)
		enc.SetIndent("", "  ")
		if err := enc.Encode(built.Config); err != nil {
			return err
		}
		changed, err := writeFileAtomic(dst, buf.Bytes(), 0o600)
		if err != nil {
			return fmt.Errorf("не удалось записать %s: %w", dst, err)
		}
		return writeJSON(stdout, map[string]any{
			"ok":       true,
			"out_path": dst,
			"changed":  changed,
			"summary":  built.Summary,
		})
	}

	if *withMeta {
		return writeJSON(stdout, built)
	}
	return writeJSON(stdout, built.Config)
}

func cmdFilterTopNodes(s *spec.Spec, args []string, stdin io.Reader, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("filter-top-nodes", flag.ContinueOnError)
	fs.SetOutput(stderr)
	inPath := fs.String("in", "", "путь к JSON со списком узлов или ответом Clash /proxies")
	limit := fs.Int("limit", 5, "максимальное количество узлов")
	group := fs.String("group", "VPN", "группа Clash API при передаче /proxies")
	excludeRegex := fs.String("exclude-regex", "", "переопределить regex исключения узлов")
	if err := fs.Parse(args); err != nil {
		return err
	}

	raw, err := readInput(*inPath, stdin)
	if err != nil {
		return err
	}
	raw = bytes.TrimPrefix(raw, []byte("\xef\xbb\xbf"))

	res, err := nodes.FilterTopNodesJSON(s, raw, nodes.FilterOptions{
		Limit:        *limit,
		Group:        *group,
		ExcludeRegex: *excludeRegex,
	})
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}

func cmdPickWork(s *spec.Spec, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("pick-work", flag.ContinueOnError)
	fs.SetOutput(stderr)
	timeoutMs := fs.Int("timeout-ms", 1500, "таймаут DNS и UDP:500 IKEv2 зонда в миллисекундах")
	hostsCSV := fs.String("hosts", "", "список хостов через запятую (по умолчанию пул из spec.json)")
	excludeCSV := fs.String("exclude", "", "хосты с пониженным приоритетом через запятую")
	if err := fs.Parse(args); err != nil {
		return err
	}

	if *timeoutMs <= 0 {
		*timeoutMs = 1500
	}
	res := ike.PickWork(context.Background(), s, ike.PickOptions{
		Hosts:        splitCommaList(*hostsCSV),
		ExcludeHosts: splitCommaList(*excludeCSV),
		Timeout:      time.Duration(*timeoutMs) * time.Millisecond,
	})
	return writeJSON(stdout, res)
}

func cmdProbeAI(s *spec.Spec, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("probe-ai", flag.ContinueOnError)
	fs.SetOutput(stderr)
	service := fs.String("service", "all", "сервис ИИ (claude|chatgpt|gemini|cursor|perplexity|all или алиас)")
	clashAPI := fs.String("clash-api", "", "адрес Clash API (например http://127.0.0.1:9090)")
	secret := fs.String("secret", "", "секрет Clash API")
	proxyURL := fs.String("proxy", "", "опциональный HTTP/SOCKS5 прокси")
	timeoutMs := fs.Int("timeout-ms", 7000, "таймаут проверки одного сервиса в миллисекундах")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *timeoutMs <= 0 {
		*timeoutMs = 7000
	}
	res, err := aiprobe.Probe(context.Background(), s, *service, aiprobe.ProbeOptions{
		ClashAPI: *clashAPI,
		Secret:   *secret,
		ProxyURL: *proxyURL,
		Timeout:  time.Duration(*timeoutMs) * time.Millisecond,
	})
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}

func cmdAutoPickAI(s *spec.Spec, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("auto-pick-ai", flag.ContinueOnError)
	fs.SetOutput(stderr)
	service := fs.String("service", "all", "сервис ИИ (claude|chatgpt|gemini|cursor|perplexity|all или алиас)")
	clashAPI := fs.String("clash-api", "http://127.0.0.1:9090", "адрес Clash API")
	secret := fs.String("secret", "", "секрет Clash API")
	proxyURL := fs.String("proxy", "", "опциональный HTTP/SOCKS5 прокси")
	timeoutMs := fs.Int("timeout-ms", 7000, "таймаут одного запроса в миллисекундах")
	budgetSec := fs.Int("budget-sec", 25, "общий лимит времени подбора в секундах")
	maxCandidates := fs.Int("max-candidates", 0, "максимум кандидатов на сервис (0 = по умолчанию)")
	preferTagsCSV := fs.String("prefer-tags", "", "предпочтительные теги узлов через запятую")
	manualCSV := fs.String("manual-services", "", "ID сервисов с ручным узлом (пропустить автоподбор)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *timeoutMs <= 0 {
		*timeoutMs = 7000
	}

	manualMap := make(map[string]string)
	for _, raw := range splitCommaList(*manualCSV) {
		if svc, ok := s.FindAiService(raw); ok {
			manualMap[svc.ID] = ""
		}
	}

	opts := aiprobe.AutoPickOptions{
		ProbeOptions: aiprobe.ProbeOptions{
			ClashAPI: *clashAPI,
			Secret:   *secret,
			ProxyURL: *proxyURL,
			Timeout:  time.Duration(*timeoutMs) * time.Millisecond,
		},
		BudgetSec:       *budgetSec,
		MaxCandidates:   *maxCandidates,
		PreferFirstTags: splitCommaList(*preferTagsCSV),
		ManualServices:  manualMap,
	}

	_, isAll, err := aiprobe.ResolveServiceTarget(s, *service)
	if err != nil {
		return err
	}
	if isAll {
		res, err := aiprobe.AutoPickAll(context.Background(), s, opts)
		if err != nil {
			return err
		}
		return writeJSON(stdout, res)
	}
	res, err := aiprobe.PickCleanNode(context.Background(), s, *service, opts)
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}

func cmdRouteTest(s *spec.Spec, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("route-test", flag.ContinueOnError)
	fs.SetOutput(stderr)
	domain := fs.String("domain", "", "проверяемый домен или URL")
	listsJSON := fs.String("lists-json", "", "путь к JSON со списками доменов")
	settingsJSON := fs.String("settings-json", "", "путь к JSON с настройками Chroxy")
	rulesDir := fs.String("rules-dir", "", "каталог с бинарными .srs-правилами")
	singBoxBin := fs.String("sing-box", "", "путь к бинарнику sing-box для rule-set match")
	configPath := fs.String("config", "", "путь к sing-box.json")
	resolveDNS := fs.Bool("resolve-dns", false, "также выполнить DNS-запрос для домена")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if strings.TrimSpace(*domain) == "" {
		return fmt.Errorf("укажите --domain <домен>")
	}

	st, lists, err := route.LoadSettingsAndLists(*settingsJSON, *listsJSON)
	if err != nil {
		return err
	}
	res, err := route.TestDomain(context.Background(), s, *domain, route.Options{
		Settings:   st,
		Lists:      lists,
		RulesDir:   *rulesDir,
		SingBoxBin: *singBoxBin,
		ConfigPath: *configPath,
		ResolveDNS: *resolveDNS,
	})
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}

func cmdHumanizeError(args []string, stdin io.Reader, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("humanize-error", flag.ContinueOnError)
	fs.SetOutput(stderr)
	text := fs.String("text", "", "сырой текст ошибки (если не задан — читается stdin)")
	status := fs.Int("status", 0, "опциональный HTTP-код ответа")
	if err := fs.Parse(args); err != nil {
		return err
	}

	textExplicit := false
	fs.Visit(func(f *flag.Flag) {
		if f.Name == "text" {
			textExplicit = true
		}
	})

	input := *text
	if !textExplicit && stdin != nil {
		data, err := io.ReadAll(stdin)
		if err != nil {
			return fmt.Errorf("ошибка чтения stdin: %w", err)
		}
		input = string(data)
	}
	res := humanize.Error(input, *status)
	return writeJSON(stdout, res)
}

func cmdProfileNormalize(s *spec.Spec, args []string, stdin io.Reader, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("profile-normalize", flag.ContinueOnError)
	fs.SetOutput(stderr)
	inPath := fs.String("in", "", "путь к JSON профиля (по умолчанию stdin)")
	outPath := fs.String("out", "", "опциональный путь для записи нормализованного профиля")
	asTemplate := fs.Bool("template", false, "сформировать шаблон коллеге (автовыбор для всех ИИ, без секретов)")
	if err := fs.Parse(args); err != nil {
		return err
	}

	raw, err := readInput(*inPath, stdin)
	if err != nil {
		return err
	}
	raw = bytes.TrimPrefix(raw, []byte("\xef\xbb\xbf"))

	norm, err := profile.Normalize(s, raw, *asTemplate)
	if err != nil {
		return err
	}
	if dst := strings.TrimSpace(*outPath); dst != "" {
		var buf bytes.Buffer
		enc := json.NewEncoder(&buf)
		enc.SetEscapeHTML(false)
		enc.SetIndent("", "  ")
		if err := enc.Encode(norm); err != nil {
			return err
		}
		if _, err := writeFileAtomic(dst, buf.Bytes(), 0o644); err != nil {
			return fmt.Errorf("не удалось записать %s: %w", dst, err)
		}
	}
	return writeJSON(stdout, norm)
}

func cmdLoadSub(s *spec.Spec, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("load-sub", flag.ContinueOnError)
	fs.SetOutput(stderr)
	subURL := fs.String("url", "", "ссылка подписки (http:// или https://)")
	filePath := fs.String("file", "", "локальный файл подписки вместо скачивания")
	cacheFile := fs.String("cache-file", "", "путь к кэшу подписки (сохранить при успехе / прочитать при сбое)")
	clashAPI := fs.String("clash-api", "", "опциональный адрес Clash API для чтения текущих задержек")
	secret := fs.String("secret", "", "секрет Clash API")
	ping := fs.Bool("ping", false, "пропинговать узлы по TCP RTT и отсортировать по скорости")
	includeRaw := fs.Bool("include-raw", false, "вернуть поле raw_subscription в JSON")
	timeoutMs := fs.Int("timeout-ms", 1400, "таймаут одного TCP-пинга в миллисекундах")
	httpTimeoutSec := fs.Int("http-timeout-sec", 20, "таймаут скачивания подписки в секундах")
	if err := fs.Parse(args); err != nil {
		return err
	}
	res, err := subload.Load(context.Background(), s, subload.Options{
		URL:         *subURL,
		FilePath:    *filePath,
		CacheFile:   *cacheFile,
		ClashAPI:    *clashAPI,
		Secret:      *secret,
		Ping:        *ping,
		IncludeRaw:  *includeRaw,
		HTTPTimeout: time.Duration(*httpTimeoutSec) * time.Second,
		PingTimeout: time.Duration(*timeoutMs) * time.Millisecond,
	})
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}

func cmdClashGroups(s *spec.Spec, args []string, stdin io.Reader, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("clash-groups", flag.ContinueOnError)
	fs.SetOutput(stderr)
	inPath := fs.String("in", "", "путь к JSON ответа Clash /proxies (по умолчанию stdin)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	raw, err := readInput(*inPath, stdin)
	if err != nil {
		return err
	}
	raw = bytes.TrimPrefix(raw, []byte("\xef\xbb\xbf"))
	res, err := nodes.ParseClashGroupsJSON(s, raw)
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}

func cmdSanitizeDiag(args []string, stdin io.Reader, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("sanitize-diag", flag.ContinueOnError)
	fs.SetOutput(stderr)
	inPath := fs.String("in", "", "путь к текстовому файлу (по умолчанию stdin)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	raw, err := readInput(*inPath, stdin)
	if err != nil {
		return err
	}
	_, err = io.WriteString(stdout, diag.SanitizeText(string(raw)))
	return err
}

func cmdAiDns(args []string, stderr io.Writer) error {
	fs := flag.NewFlagSet("ai-dns", flag.ContinueOnError)
	fs.SetOutput(stderr)
	listenAddr := fs.String("listen", "127.0.0.1:16153", "адрес прослушивания UDP+TCP")
	upstreamAddr := fs.String("upstream", "127.0.0.1:16154", "адрес upstream DNS sing-box")
	udpMs := fs.Int("udp-timeout-ms", 750, "таймаут UDP upstream в мс")
	tcpMs := fs.Int("tcp-timeout-ms", 1500, "таймаут TCP upstream в мс")
	if err := fs.Parse(args); err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	return aidns.Serve(ctx, *listenAddr, *upstreamAddr, time.Duration(*udpMs)*time.Millisecond, time.Duration(*tcpMs)*time.Millisecond)
}

func cmdCheckUpdate(s *spec.Spec, args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("check-update", flag.ContinueOnError)
	fs.SetOutput(stderr)
	platform := fs.String("platform", "", "платформа (macos|windows)")
	currentVer := fs.String("current", "", "текущая версия (по умолчанию из spec.json)")
	repo := fs.String("repo", "", "репозиторий GitHub owner/name (по умолчанию из spec.json)")
	timeoutMs := fs.Int("timeout-ms", 7000, "таймаут HTTP-запроса к GitHub API в мс")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *timeoutMs <= 0 {
		*timeoutMs = 7000
	}
	res, err := update.Check(context.Background(), s, update.CheckOptions{
		Repo:           *repo,
		CurrentVersion: *currentVer,
		Platform:       *platform,
		Timeout:        time.Duration(*timeoutMs) * time.Millisecond,
	})
	if err != nil {
		return err
	}
	return writeJSON(stdout, res)
}
