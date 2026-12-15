set shell := ["bash", "-euo", "pipefail", "-c"]

run_silent := "scripts/run-silent.sh"

default:
    @just --list

# Полная быстрая параллельная проверка всего репозитория (VERBOSE=1 для полного лога)
check: ensure-core _check-parallel

[parallel]
_check-parallel: lint-py lint-sh lint-ps lint-swift check-sync test-py test-core test-mac test-win secrets

# Сборка/проверка кэша chroxy-core (вызывается 1 раз перед параллельными проверками)
ensure-core:
    @{{run_silent}} "ensure-core" python3 -c 'import sys; sys.path.insert(0, "build"); from chroxy_build_lib import ensure_host_chroxy_core; ensure_host_chroxy_core()'

# Проверка Python-кода через ruff (lint + format) и ty
lint-py:
    @{{run_silent}} "lint-py" bash -euo pipefail -c '\
        ruff check . && \
        ruff format --check . && \
        if command -v ty >/dev/null 2>&1; then ty check build scripts tests; \
        elif command -v uvx >/dev/null 2>&1; then uvx --offline ty check build scripts tests; fi'

# Unit-тесты Python-сборщиков и генератора spec.json (stdlib unittest)
test-py:
    @{{run_silent}} "test-py" python3 -m unittest discover -s tests -p "test_*.py"

# Проверка shell-скриптов через shellcheck и shfmt
lint-sh:
    @{{run_silent}} "lint-sh" bash -euo pipefail -c '\
        shellcheck -S warning scripts/run-silent.sh && \
        shfmt -d -i 4 -ci scripts/run-silent.sh'

# Линт PowerShell-скриптов Chroxy через PSScriptAnalyzer (параллельно)
lint-ps *FILES:
    @{{run_silent}} "lint-ps (pssa)" python3 scripts/lint-ps.py {{FILES}}

# Дополнительные линтеры Go (golangci-lint v2 + govulncheck, если установлены)
lint-go:
    @bash -euo pipefail -c '\
        export PATH="$PATH:$(go env GOPATH)/bin"; \
        cd core; \
        if command -v golangci-lint >/dev/null 2>&1; then golangci-lint run; else echo "SKIP: golangci-lint не установлен (brew install golangci-lint)"; fi; \
        if command -v govulncheck >/dev/null 2>&1; then govulncheck ./...; else echo "SKIP: govulncheck не установлен (go install golang.org/x/vuln/cmd/govulncheck@latest)"; fi'

# Линт Swift через встроенный swift format (конфиг mac/.swift-format, кроме GeneratedSpec.swift)
lint-swift:
    @{{run_silent}} "lint-swift" bash -euo pipefail -c '\
        files=(); \
        while IFS= read -r f; do \
            [[ "$(basename "$f")" == "GeneratedSpec.swift" ]] && continue; \
            files+=("$f"); \
        done < <(find mac/src mac/Tests -name "*.swift" -type f | sort); \
        swift format lint --configuration mac/.swift-format --strict "${files[@]}"'

# Проверка синхронности SSOT shared/spec.json
check-sync:
    @{{run_silent}} "check-sync" python3 build/gen-spec.py --check

# Генерация производных файлов из shared/spec.json
sync:
    python3 build/gen-spec.py

# Полный набор быстрых тестов Chroxy (Go + Swift + PowerShell)
test-chroxy: ensure-core _test-chroxy-parallel

[parallel]
_test-chroxy-parallel: test-core test-mac lint-swift test-win lint-ps

test-core:
    @{{run_silent}} "chroxy-core (go)" bash -euo pipefail -c 'cd core && go vet ./... && go test -failfast -race ./...'

test-mac:
    @{{run_silent}} "chroxy-mac (swift)" bash -euo pipefail -c '\
        core_bin=$(python3 -c '\''import sys; sys.path.insert(0, "build"); from chroxy_build_lib import ensure_host_chroxy_core; print(ensure_host_chroxy_core())'\''); \
        extra=(); \
        if [[ -d /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing ]]; then \
            extra=(-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing); \
        fi; \
        (cd mac && swift build -c debug --scratch-path .build/dev --build-tests "${extra[@]}" && CHROXY_CORE_BIN="$core_bin" swift test --skip-build --scratch-path .build/dev "${extra[@]}"); \
        python3 build/build-mac.py --validate-only --skip-swift-build'

test-win:
    @{{run_silent}} "chroxy-win (ps1+pester)" bash -euo pipefail -c '\
        python3 build/build-win.py --validate-only; \
        core_bin=$(python3 -c '\''import sys; sys.path.insert(0, "build"); from chroxy_build_lib import ensure_host_chroxy_core; print(ensure_host_chroxy_core())'\''); \
        CHROXY_CORE_BIN="$core_bin" pwsh -NoProfile -Command "Import-Module Pester; \$cfg = New-PesterConfiguration; \$cfg.Run.Path = '\''win/tests'\''; \$cfg.Run.Exit = \$true; \$cfg.Output.Verbosity = '\''Minimal'\''; Invoke-Pester -Configuration \$cfg"'

# Сборки Chroxy (результаты в dist/)
build-mac-fast:
    python3 build/build-mac.py --fast

build-mac *ARGS:
    python3 build/build-mac.py {{ARGS}}

build-win-fast:
    python3 build/build-win.py --offline --exe --fast-exe

build-win *ARGS:
    python3 build/build-win.py --offline --exe {{ARGS}}

# Пакетный релиз Chroxy сразу под macOS и Windows (sync + check + lint-go + параллельная сборка + SHA256SUMS)
release *ARGS:
    python3 build/release-chroxy.py {{ARGS}}

# Проверка безопасности текущих изменений и секретов
secrets:
    @{{run_silent}} "secrets (gitleaks)" gitleaks protect --no-banner

# Диагностика установленных утилит и git remote
doctor:
    #!/usr/bin/env python3
    import os
    import shutil
    import subprocess
    from pathlib import Path
    go_bin = subprocess.run(["go", "env", "GOPATH"], capture_output=True, text=True).stdout.strip()
    if go_bin:
        os.environ["PATH"] = os.environ.get("PATH", "") + ":" + str(Path(go_bin) / "bin")
    req = ["just", "ruff", "shellcheck", "shfmt", "gitleaks", "go", "swift", "pwsh", "lefthook", "git"]
    opt = ["ty", "golangci-lint", "govulncheck", "makensis", "gh"]
    print("Required:", ", ".join(f"{c}={'OK' if shutil.which(c) else 'MISSING'}" for c in req))
    print("Optional:", ", ".join(f"{c}={'OK' if shutil.which(c) else '-'}" for c in opt))
    rem = subprocess.run(["git", "remote", "-v"], capture_output=True, text=True).stdout.strip()
    print("Git remote:", rem.splitlines()[0] if rem else "NONE (локальный репо без remote!)")

# Быстрая настройка git-хуков после клонирования
setup:
    lefthook install
