@{
    Severity     = @('Error', 'ParseError', 'Warning')
    ExcludeRules = @(
        # В Git все .ps1 хранятся в UTF-8 без BOM (LF); BOM добавляется только в dist-артефактах build-win.py.
        'PSUseBOMForUnicodeEncodedFile',
        # Утилиты CLI/установщика намеренно пишут цветной статус в консоль пользователя.
        'PSAvoidUsingWriteHost',
        # Имена внутренних функций Windows-клиента следуют единому словарю проекта.
        'PSUseSingularNouns',
        'PSUseShouldProcessForStateChangingFunctions',
        'PSUseApprovedVerbs',
        # $global:WinVpnLogQueue используется для передачи очереди логов в фоновый runspace.
        'PSAvoidGlobalVars'
    )
}
