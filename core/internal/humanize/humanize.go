package humanize

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"
)

const defaultFallbackMessage = "Не удалось выполнить операцию. Попробуйте ещё раз или сохраните отчёт для помощи."

// Result is the JSON output of `chroxy-core humanize-error`.
type Result struct {
	Message     string `json:"message"`
	MatchedRule string `json:"matched_rule"`
}

var (
	reAppleScriptPrefix = regexp.MustCompile(`(?i)^\d+:\d+:\s*(?:execution error|ошибка выполнения|script error):\s*`)
	rePSPrefix          = regexp.MustCompile(`(?i)^(?:Exception calling "[^"]*" with "\d+" argument\(s\):\s*|Исключение при вызове [^:]+:\s*)+`)
	reTrailingCode      = regexp.MustCompile(`\s*\(\-?\d+\)\s*$`)
	reErrorPrefix       = regexp.MustCompile(`(?i)^(?:ошибка:\s*)+`)
	reRemoteHTTPErr     = regexp.MustCompile(`(?i)remote server returned an error:\s*\((\d+)\)`)
	reWinAccessDenied   = regexp.MustCompile(`(?i)access to the path .* denied|access is denied|отказано в доступе`)
	reDNSNotFound       = regexp.MustCompile(`(?i)remote name could not be resolved|hostname could not be found|cannot find host|host.*not found|name or service not known|no such host|не удается разрешить удаленное имя|-1003`)
	reRas691            = regexp.MustCompile(`(?i)(?:rasdial|ikev2|парол|логин|код\s*691).*\b691\b|\b691\b.*(?:rasdial|ikev2|парол|логин)`)
	reRasNet            = regexp.MustCompile(`(?i)(?:rasdial|код|error)\s*(809|812|789|800|13801)\b`)
	reMultiSpace        = regexp.MustCompile(`\s+`)
)

// FormatHTTPStatus converts an HTTP status code to a clear Russian error message.
func FormatHTTPStatus(status int) string {
	switch {
	case status == 0:
		return "Нет ответа от сервера (таймаут или обрыв соединения)."
	case status == 401 || status == 403:
		return fmt.Sprintf("Доступ отклонён сервером (HTTP %d).", status)
	case status == 404:
		return "Проверочный адрес недоступен (HTTP 404)."
	case status == 429:
		return "Слишком много запросов (HTTP 429)."
	case status >= 500 && status <= 599:
		return fmt.Sprintf("Временный сбой сервера (HTTP %d).", status)
	default:
		return fmt.Sprintf("Сервер вернул код HTTP %d.", status)
	}
}

func containsAny(low string, needles ...string) bool {
	for _, n := range needles {
		if strings.Contains(low, n) {
			return true
		}
	}
	return false
}

// Error translates a raw macOS/Windows/Go technical error string (and optional HTTP status)
// into a concise user-friendly Russian message.
func Error(raw string, httpStatus int) Result {
	text := strings.TrimSpace(raw)
	if text == "" {
		if httpStatus > 0 {
			return Result{Message: FormatHTTPStatus(httpStatus), MatchedRule: "http_status"}
		}
		return Result{Message: defaultFallbackMessage, MatchedRule: "empty"}
	}

	preLow := strings.ToLower(text)
	if containsAny(preLow, "(-128)", "user canceled", "отменено пользователем") {
		return Result{Message: "Действие отменено пользователем.", MatchedRule: "user_canceled"}
	}
	if containsAny(preLow, "-1743", "not authorized to send apple events") {
		return Result{
			Message:     "macOS заблокировала запрос прав администратора — разрешите доступ в Системных настройках (Конфиденциальность и безопасность -> Автоматизация).",
			MatchedRule: "apple_events_denied",
		}
	}

	text = reAppleScriptPrefix.ReplaceAllString(text, "")
	text = rePSPrefix.ReplaceAllString(text, "")
	text = reTrailingCode.ReplaceAllString(text, "")
	text = reErrorPrefix.ReplaceAllString(text, "")
	text = strings.TrimSpace(text)
	low := strings.ToLower(text)

	if reRas691.MatchString(low) {
		return Result{
			Message:     "Неверный логин или пароль рабочего VPN (код 691).",
			MatchedRule: "ras_691",
		}
	}
	if reRasNet.MatchString(low) {
		return Result{
			Message:     "Сервер рабочего VPN не отвечает или IKEv2 заблокирован сетью.",
			MatchedRule: "ras_network",
		}
	}
	if reWinAccessDenied.MatchString(low) {
		return Result{
			Message:     "Недостаточно прав доступа — запустите Chroxy от имени администратора.",
			MatchedRule: "win_access_denied",
		}
	}
	if containsAny(low, "permission denied", "operation not permitted", "don’t have permission", "don't have permission") {
		return Result{
			Message:     "Недостаточно прав доступа. Убедитесь, что Chroxy запущен из папки «Программы», и введите пароль Mac.",
			MatchedRule: "mac_permission_denied",
		}
	}
	if containsAny(low, "код 15)", "код -15)") {
		return Result{
			Message:     "Операция заняла слишком много времени и была остановлена.",
			MatchedRule: "process_timeout",
		}
	}
	if reDNSNotFound.MatchString(low) {
		return Result{
			Message:     "Не удалось найти адрес сервера (проверьте интернет или DNS).",
			MatchedRule: "dns_lookup",
		}
	}
	if containsAny(low, "timed out", "timeout", "context deadline exceeded", "-1001", "таймаут запроса", "время ожидания") {
		return Result{
			Message:     "Превышено время ожидания ответа (сервер не отвечает).",
			MatchedRule: "timeout",
		}
	}
	if containsAny(low, "appears to be offline", "-1009", "not connected to internet") {
		return Result{
			Message:     "Нет подключения к интернету.",
			MatchedRule: "offline",
		}
	}
	if containsAny(low,
		"could not connect to the server",
		"cannot connect to host",
		"unable to connect to the remote server",
		"actively refused",
		"connection refused",
		"невозможно соединиться с удаленным сервером",
		"-1004",
	) {
		return Result{
			Message:     "Не удалось подключиться к серверу.",
			MatchedRule: "connect_failed",
		}
	}
	if containsAny(low, "network connection was lost", "connection reset by peer", "unexpected eof", "-1005") {
		return Result{
			Message:     "Соединение было прервано.",
			MatchedRule: "connection_lost",
		}
	}
	if m := reRemoteHTTPErr.FindStringSubmatch(text); len(m) == 2 {
		if code, err := strconv.Atoi(m[1]); err == nil {
			return Result{Message: FormatHTTPStatus(code), MatchedRule: "http_status"}
		}
	}
	if containsAny(low,
		"underlying connection was closed",
		"ssl/tls",
		"ssl error",
		"secure channel",
		"x509:",
		"tls",
		"certificate",
		"authentication failed",
		"базовое соединение закрыто",
		"-1200",
		"-1202",
	) {
		return Result{
			Message:     "Ошибка защищённого соединения (TLS/SSL).",
			MatchedRule: "tls_error",
		}
	}
	if low == "cancelled" || low == "canceled" || strings.Contains(low, "-999") {
		return Result{
			Message:     "Запрос был отменён.",
			MatchedRule: "cancelled",
		}
	}
	if containsAny(low,
		"couldn’t be read because it isn’t in the correct format",
		"couldn't be read because it isn't in the correct format",
		"the data couldn",
	) {
		return Result{
			Message:     "Получен некорректный ответ от службы Chroxy (попробуйте повторить).",
			MatchedRule: "invalid_format",
		}
	}
	if containsAny(low, "no such file", "doesn’t exist", "doesn't exist") {
		return Result{
			Message:     "Нужный файл не найден.",
			MatchedRule: "file_not_found",
		}
	}
	if containsAny(low, "sing-box check failed", "ошибка проверки sing-box") {
		return Result{
			Message:     "Некорректная конфигурация туннеля — проверьте ссылку подписки или свой узел ИИ.",
			MatchedRule: "sing_box_check",
		}
	}
	if strings.Contains(low, "ошибка проверки /etc/pf.conf") {
		return Result{
			Message:     "Не удалось применить правила фаервола macOS (PF). Подробности сохранены в отчёте.",
			MatchedRule: "pf_check",
		}
	}
	if low == "clash api не настроен." || low == "clash api не настроен" {
		return Result{
			Message:     "Туннель Chroxy ещё не настроен — сначала нажмите «Установить и запустить».",
			MatchedRule: "clash_not_configured",
		}
	}
	if low == "clash api не отвечает." || low == "clash api не отвечает" {
		return Result{
			Message:     "Туннель Chroxy сейчас не отвечает — нажмите «Перезапустить».",
			MatchedRule: "clash_not_responding",
		}
	}

	if httpStatus > 0 {
		return Result{Message: FormatHTTPStatus(httpStatus), MatchedRule: "http_status"}
	}

	var nonEmpty []string
	for _, ln := range strings.Split(text, "\n") {
		t := strings.TrimSpace(ln)
		if t != "" {
			nonEmpty = append(nonEmpty, t)
		}
	}
	chosen := ""
	for _, ln := range nonEmpty {
		l := strings.ToLower(ln)
		if !strings.HasPrefix(l, "at ") && !strings.HasPrefix(l, "goroutine ") && !strings.HasPrefix(l, "stack trace") {
			chosen = ln
			break
		}
	}
	if chosen == "" && len(nonEmpty) > 0 {
		chosen = nonEmpty[0]
	}
	chosen = strings.TrimSpace(reMultiSpace.ReplaceAllString(chosen, " "))
	if chosen == "" {
		return Result{Message: defaultFallbackMessage, MatchedRule: "empty"}
	}
	runes := []rune(chosen)
	if len(runes) > 240 {
		chosen = string(runes[:239]) + "…"
	}
	return Result{Message: chosen, MatchedRule: "fallback"}
}
