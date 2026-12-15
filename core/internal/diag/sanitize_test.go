package diag

import "testing"

func TestSanitizeText(t *testing.T) {
	in := "" +
		"sub=https://secret.example.invalid/token/abc123\n" +
		"ok1=https://github.com/SagerNet/sing-box/releases\n" +
		"ok2=https://www.wintun.net/builds/wintun-0.14.1.zip\n" +
		"ok3=https://api.openai.com/v1/models\n" +
		"ok4=https://yandex.ru/\n" +
		"ok5=https://api.github.com/repos/Aatem/chroxy/releases/latest\n" +
		"uri=vless://uuid@203.0.113.10:443?pbk=abc#Node\n" +
		"auth=Authorization: Bearer super_secret.token-123\n"

	got := SanitizeText(in)
	want := "" +
		"sub=<URL_СКРЫТ>\n" +
		"ok1=https://github.com/SagerNet/sing-box/releases\n" +
		"ok2=https://www.wintun.net/builds/wintun-0.14.1.zip\n" +
		"ok3=https://api.openai.com/v1/models\n" +
		"ok4=https://yandex.ru/\n" +
		"ok5=https://api.github.com/repos/Aatem/chroxy/releases/latest\n" +
		"uri=<URI_СКРЫТ>\n" +
		"auth=Authorization: Bearer <СЕКРЕТ_СКРЫТ>\n"

	if got != want {
		t.Fatalf("SanitizeText mismatch:\ngot:\n%s\nwant:\n%s", got, want)
	}
}
