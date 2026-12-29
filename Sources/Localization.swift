import Foundation

enum AppLanguage {
    static let overrideDefaultsKey = "appLanguageOverride"

    /// Explicit user language override ("en" or "ru"), or nil to follow macOS system language.
    static var overrideCode: String? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: overrideDefaultsKey)?.lowercased(),
                  raw == "en" || raw == "ru" else {
                return nil
            }
            return raw
        }
        set {
            if let code = newValue?.lowercased(), code == "en" || code == "ru" {
                UserDefaults.standard.set(code, forKey: overrideDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: overrideDefaultsKey)
            }
        }
    }

    static var isRussian: Bool {
        if let overrideCode {
            return overrideCode == "ru"
        }
        guard let preferred = Locale.preferredLanguages.first?.lowercased() else { return true }
        return preferred.hasPrefix("ru") || preferred.hasPrefix("uk") || preferred.hasPrefix("be")
    }
}

enum AppThemeMode: String, CaseIterable {
    case system
    case light
    case dark

    var title: String {
        switch self {
        case .system: return L10n.themeSystem
        case .light: return L10n.themeLight
        case .dark: return L10n.themeDark
        }
    }
}

enum L10n {
    private static func t(_ ru: String, _ en: String) -> String {
        AppLanguage.isRussian ? ru : en
    }

    static var appTitle: String { t("Буфер обмена", "Clipboard") }
    static var searchPlaceholder: String { t("Поиск по истории за 3 дня…", "Search 3-day history…") }
    static var clearButton: String { t("Очистить", "Clear") }
    static var clearTooltip: String { t("Удалить незакреплённые записи", "Clear unpinned items") }
    static var confirmClearTitle: String { t("Очистить всю незакреплённую историю?", "Clear all unpinned history?") }
    static var closeTooltip: String { t("Закрыть (Esc)", "Close (Esc)") }
    static var settingsTooltip: String { t("Настройки", "Settings") }

    static var tabAll: String { t("Все", "All") }
    static var tabPinned: String { t("Закрепы", "Pinned") }
    static var tabImages: String { t("Картинки", "Images") }
    static var tabFiles: String { t("Файлы", "Files") }

    static var hotkeySection: String { t("Комбинация клавиш", "Shortcut") }
    static var themeSection: String { t("Тема оформления", "Appearance") }
    static var themeSystem: String { t("Как в системе", "System") }
    static var themeLight: String { t("Светлая (чистый белый)", "Light") }
    static var themeDark: String { t("Тёмная (графит)", "Dark") }

    static var launchAtLogin: String { t("Запускать при включении Мака", "Launch at login") }
    static var hideOnScreenShare: String { t("Просить macOS скрывать окно (может не сработать)", "Ask macOS to hide this window (may not work)") }
    static var hideContents: String { t("Скрыть тексты", "Hide contents") }
    static var hiddenContentVoiceOverLabel: String { t("Содержимое скрыто", "Hidden content") }
    static var allowUniversalClipboard: String { t("Запоминать буфер с iPhone (Universal Clipboard)", "Capture iPhone Universal Clipboard") }
    static var autoCleanTrackingURLs: String { t("Очищать ссылки от меток слежения (utm, fbclid…)", "Auto-clean tracking parameters from URLs") }
    static var pause15Min: String { t("Приостановить запись на 15 минут", "Pause capture for 15 minutes") }
    static var resumeCapture: String { t("Возобновить запись буфера", "Resume clipboard capture") }
    static var pausedStatusTooltip: String { t("Буфер обмена (на паузе)", "Clipboard (paused)") }
    static var enableAutoPasteMenu: String { t("Разрешить автовставку в Настройках…", "Enable Auto-Paste in Settings…") }
    static var permissionsWizardMenu: String { t("Настройка разрешений…", "Permissions & Setup…") }
    static var clearHistoryMenu: String { t("Очистить историю (кроме закреплённых)", "Clear history (keep pinned)") }
    static var openClipboardMenu: String { t("Открыть буфер обмена", "Open Clipboard") }
    static var quitApp: String { t("Выйти из приложения", "Quit") }

    static var accessibilityTitle: String { t("Включите автовставку одним кликом", "Enable one-click auto-paste") }
    static var accessibilitySubtitle: String { t("Без доступа запись копируется, но нужно нажать ⌘V", "Without permission items copy only; press ⌘V to paste") }
    static var enableButton: String { t("Включить", "Enable") }

    static var pasteboardDeniedTitle: String { t("macOS блокирует чтение буфера обмена", "macOS is blocking clipboard reading") }
    static var pasteboardDeniedSubtitle: String { t("Откройте Настройки → Вставка из других приложений → Всегда разрешать", "Open Settings → Paste from Other Apps → Always Allow") }
    static var pasteboardAskTitle: String { t("Разрешите постоянное чтение буфера", "Allow background clipboard reading") }
    static var pasteboardAskSubtitle: String { t("Выберите «Всегда разрешать», чтобы macOS не спрашивала при каждом ⌘C", "Choose Always Allow so macOS does not prompt on every ⌘C") }
    static var openSettingsButton: String { t("Настройки", "Settings") }

    static var keychainLockedTitle: String { t("Нет доступа к Связке ключей macOS", "Keychain access denied or locked") }
    static var keychainLockedSubtitle: String { t("История защищена и не удалена. Разрешите доступ и нажмите «Повторить».", "Your history is safe and untouched. Grant access and click Retry.") }
    static var retryButton: String { t("Повторить", "Retry") }

    static var hotkeyConflictTitle: String { t("Комбинация клавиш занята другой программой", "Shortcut is already used by another app") }
    static var hotkeyConflictSubtitle: String { t("Выберите другую комбинацию в меню настроек ⚙", "Pick another shortcut in Settings ⚙") }

    static var pausedBannerTitle: String { t("Запись буфера на паузе", "Clipboard capture is paused") }
    static var resumeButton: String { t("Возобновить", "Resume") }

    static var emptySearchTitle: String { t("Ничего не найдено", "No matches found") }
    static var emptySearchSubtitle: String { t("Попробуйте другой запрос", "Try a different search query") }
    static var emptyPinnedTitle: String { t("Нет закреплённых записей", "No pinned items") }
    static var emptyPinnedSubtitle: String { t("Нажмите на булавку справа от записи,\nчтобы сохранить её навсегда", "Click the pin icon on any item\nto keep it forever") }
    static var emptyImagesTitle: String { t("Пока нет скопированных картинок", "No images captured yet") }
    static var emptyImagesSubtitle: String { t("Сделайте скриншот или скопируйте картинку —\nона появится здесь", "Take a screenshot or copy an image —\nit will appear here") }
    static var emptyFilesTitle: String { t("Пока нет скопированных файлов", "No files captured yet") }
    static var emptyFilesSubtitle: String { t("Скопируйте файл или папку в Finder через ⌘C", "Copy any file or folder in Finder with ⌘C") }
    static var emptyAllTitle: String { t("История буфера пока пуста", "Clipboard history is empty") }
    static func emptyAllSubtitle(_ shortcut: String) -> String {
        AppLanguage.isRussian
            ? "Скопируйте текст, картинку или файл через ⌘C.\nОни сохранятся на 3 дня, а по \(shortcut) можно выбрать и вставить."
            : "Copy any text, image, or file with ⌘C.\nItems are kept for 3 days — press \(shortcut) anytime to paste."
    }

    static var footerHint: String { t("↵ вставить · ⇧↵ чистый текст · Пробел просмотр", "↵ paste · ⇧↵ plain text · Space preview") }
    static var pinTooltip: String { t("Закрепить (не удалять через 3 дня)", "Pin (keep forever)") }
    static var unpinTooltip: String { t("Открепить", "Unpin") }
    static var deleteTooltip: String { t("Удалить запись", "Delete item") }
    static var confirmDeletePinnedTitle: String { t("Удалить закреплённую запись?", "Delete pinned item?") }
    static var confirmDeleteButton: String { t("Удалить", "Delete") }
    static var cancelButton: String { t("Отмена", "Cancel") }
    static var undoDeletedText: String { t("Запись удалена", "Item deleted") }
    static var undoButton: String { t("Вернуть (⌘Z)", "Undo (⌘Z)") }

    static var ctxPaste: String { t("Вставить (↵)", "Paste (↵)") }
    static var ctxPastePlain: String { t("Вставить чистый текст (⇧↵)", "Paste Plain Text (⇧↵)") }
    static var ctxCopyOnly: String { t("Скопировать без вставки", "Copy Without Pasting") }
    static var ctxQuickLook: String { t("Просмотр целиком (Пробел)", "Quick Preview (Space)") }
    static var ctxOpenLink: String { t("Открыть ссылку в браузере", "Open Link in Browser") }
    static var ctxCleanURL: String { t("Очистить ссылку", "Clean Tracking URL") }
    static var ctxRestoreOriginalURL: String { t("Вернуть исходную ссылку", "Restore Original URL") }
    static var ctxTransformMenu: String { t("Преобразовать…", "Transform…") }
    static var ctxAddToQueue: String { t("Добавить в очередь", "Add to Paste Queue") }
    static var ctxRemoveFromQueue: String { t("Убрать из очереди", "Remove from Paste Queue") }
    static var ctxExtractTextOCR: String { t("Извлечь текст (OCR)", "Extract Text (OCR)") }
    static var ctxRevealInFinder: String { t("Показать в Finder", "Reveal in Finder") }
    static var ctxPin: String { t("Закрепить", "Pin") }
    static var ctxUnpin: String { t("Открепить", "Unpin") }
    static var ctxDelete: String { t("Удалить", "Delete") }

    static var quickLookTitle: String { t("Просмотр записи", "Item Preview") }
    static var quickLookClose: String { t("Закрыть", "Close") }
    static var quickLookShortcutHint: String { t("Пробел / Esc", "Space / Esc") }
    static func quickLookTruncatedNote(shown: Int, total: Int) -> String {
        AppLanguage.isRussian
            ? "Показаны первые \(shown) из \(total) симв. — нажмите «Вставить» для полного текста"
            : "Showing first \(shown) of \(total) chars — click Paste for full text"
    }

    static var missingFileBadge: String { t("Файл перемещён или удалён", "File moved or deleted") }
    static var otpBadge: String { t("Код · удалится через 1 мин", "Code · auto-clears in 1 min") }
    static var formattedBadge: String { t("Формат", "Rich") }
    static func truncatedBadge(originalBytes: Int) -> String {
        let mb = Double(originalBytes) / (1024.0 * 1024.0)
        let formatted = String(format: "%.1f", mb)
        return AppLanguage.isRussian
            ? "Обрезано до 5 МБ из \(formatted) МБ"
            : "Truncated to 5 MB of \(formatted) MB"
    }

    static var imageDefaultLabel: String { t("Изображение", "Image") }

    // MARK: - Paste Queue

    static var queueRecordStartTooltip: String { t("Начать запись очереди вставки (⌃⌥C)", "Start Paste Queue recording (⌃⌥C)") }
    static var queueRecordStopTooltip: String { t("Остановить запись очереди (⌃⌥C)", "Stop Paste Queue recording (⌃⌥C)") }
    static var queueMenuStartRecord: String { t("Очередь: начать запись (⌃⌥C)", "Queue: Start Recording (⌃⌥C)") }
    static var queueMenuStopRecord: String { t("Очередь: остановить запись (⌃⌥C)", "Queue: Stop Recording (⌃⌥C)") }
    static func queueMenuPasteNext(count: Int, order: PasteQueueOrder) -> String {
        AppLanguage.isRussian
            ? "Вставить следующее из очереди (\(count) · \(order.badge)) (⌃⌥V)"
            : "Paste Next from Queue (\(count) · \(order.badge)) (⌃⌥V)"
    }
    static func queueMenuOrderToggle(_ order: PasteQueueOrder) -> String {
        let next = (order == .fifo) ? "LIFO" : "FIFO"
        return AppLanguage.isRussian
            ? "Порядок очереди: \(order.badge) (переключить на \(next))"
            : "Queue Order: \(order.badge) (switch to \(next))"
    }
    static var queueMenuClear: String { t("Очистить очередь", "Clear Paste Queue") }
    static func queueBarTitle(count: Int, order: PasteQueueOrder, isRecording: Bool) -> String {
        if AppLanguage.isRussian {
            return isRecording
                ? "Очередь (запись): \(count) · \(order.badge)"
                : "Очередь: \(count) · \(order.badge)"
        }
        return isRecording
            ? "Queue (rec): \(count) · \(order.badge)"
            : "Queue: \(count) · \(order.badge)"
    }
    static var queuePasteNextButton: String { t("Вставить след.", "Paste Next") }
    static var queueClearButton: String { t("Очистить", "Clear") }
    static var queueStatusRecordingOn: String { t("Запись очереди включена (⌃⌥V — вставить следующее)", "Queue recording ON (⌃⌥V to paste next)") }
    static var queueStatusRecordingOff: String { t("Запись очереди остановлена", "Queue recording stopped") }
    static var queueStatusFinished: String { t("Очередь вставки завершена", "Paste queue finished") }
    static var queueStatusEmpty: String { t("Очередь вставки пуста", "Paste queue is empty") }
    static var queueStatusAdded: String { t("Добавлено в очередь вставки", "Added to paste queue") }

    // MARK: - URL Sanitizer

    static func cleanedURLBadge(count: Int) -> String {
        AppLanguage.isRussian ? "Очищена (−\(count))" : "Cleaned (−\(count))"
    }
    static var restoreOriginalShortButton: String { t("Вернуть", "Restore") }
    static func urlCleanedStatus(count: Int) -> String {
        AppLanguage.isRussian
            ? "Ссылка очищена (удалено меток: \(count))"
            : "URL cleaned (removed \(count) tracking params)"
    }
    static var urlRestoredStatus: String { t("Исходная ссылка возвращена", "Original URL restored") }

    // MARK: - Text Transformations

    static func transformTitle(_ kind: TextTransformKind) -> String {
        switch kind {
        case .uppercase: return "UPPERCASE"
        case .lowercase: return "lowercase"
        case .titleCase: return "Title Case"
        case .camelCase: return "camelCase"
        case .snakeCase: return "snake_case"
        case .kebabCase: return "kebab-case"
        case .unwrapPdfLineBreaks: return t("Очистить переносы из PDF", "Unwrap PDF Line Breaks")
        case .markdownList: return t("Список Markdown (- …)", "Markdown List (- …)")
        case .markdownQuote: return t("Цитата Markdown (> …)", "Markdown Quote (> …)")
        }
    }

    // MARK: - Local OCR (Apple Vision)

    static var ocrButtonShort: String { t("OCR", "OCR") }
    static var ocrRunningStatus: String { t("Распознаю текст локально…", "Extracting text on-device…") }
    static func ocrCopiedStatus(charCount: Int) -> String {
        AppLanguage.isRussian
            ? "Текст скопирован (\(charCount) симв.)"
            : "Text copied (\(charCount) chars)"
    }
    static func ocrSecretNotSavedStatus(charCount: Int) -> String {
        AppLanguage.isRussian
            ? "Текст скопирован (\(charCount) симв.), секрет не сохранён в историю"
            : "Text copied (\(charCount) chars); secret was not saved to history"
    }
    static var ocrNoTextStatus: String { t("Текст не найден", "No text found") }

    // MARK: - Onboarding & Permissions Wizard

    static var onboardingWindowTitle: String { t("Nulva Clipboard — Настройка разрешений", "Nulva Clipboard — Permissions & Setup") }
    static var onboardingBrandTitle: String { "Nulva Clipboard" }
    static var onboardingBetaBadge: String { t("Открытая бета", "Open Beta") }
    static var onboardingPrivacyTagline: String {
        t(
            "Локальная зашифрованная история буфера обмена. Без облака, аналитики и сетевых запросов.",
            "Local encrypted clipboard history. Zero cloud, zero analytics, zero network requests."
        )
    }
    static var onboardingStep1Title: String { t("1. Универсальный доступ (автовставка)", "1. Accessibility (Auto-Paste)") }
    static var onboardingStep1Body: String {
        t(
            "Нужен только для вставки выбранной записи в активное окно по клику или Enter и открытия списка рядом с курсором. Без него запись копируется в буфер — достаточно нажать ⌘V.",
            "Used only to paste your chosen item into the active app on click or Enter and position the window near your text cursor. Without it, items copy to the clipboard and you press ⌘V."
        )
    }
    static var onboardingStep1Button: String { t("Открыть Универсальный доступ", "Open Accessibility Settings") }
    static var onboardingStep2Title: String { t("2. Вставка из других приложений (macOS 15.4+ / 26)", "2. Paste from Other Apps (macOS 15.4+ / 26)") }
    static var onboardingStep2Body: String {
        t(
            "В macOS 15.4+ и macOS 26 система спрашивает разрешение при чтении буфера. Выберите «Всегда разрешать», чтобы история записывалась тихо, без повторных запросов на каждый ⌘C.",
            "On macOS 15.4+ and macOS 26, macOS prompts before apps read the clipboard. Choose Always Allow so history records silently without a prompt on every ⌘C."
        )
    }
    static var onboardingStep2Button: String { t("Открыть настройки вставки", "Open Paste Settings") }
    static var onboardingStatusGranted: String { t("Разрешено", "Granted") }
    static var onboardingStatusNotGranted: String { t("Не выдано", "Not granted") }
    static var onboardingStatusAsk: String { t("Спрашивать каждый раз", "Ask every time") }
    static var onboardingStatusDenied: String { t("Заблокировано", "Blocked") }
    static func onboardingShortcutHint(_ shortcut: String) -> String {
        AppLanguage.isRussian
            ? "Открыть историю из любого приложения: \(shortcut)"
            : "Open clipboard history from any app: \(shortcut)"
    }
    static var onboardingPrivacyFootnote: String {
        t(
            "Менеджеры паролей, банковские карты, приватные ключи и одноразовые 2FA-коды защищены автоматически.",
            "Password managers, payment cards, private keys, and one-time 2FA codes are protected automatically."
        )
    }
    static var onboardingRecheckButton: String { t("Проверить снова", "Check again") }
    static var onboardingDoneButton: String { t("Открыть буфер обмена", "Open Clipboard") }

    static func itemCount(_ count: Int) -> String {
        if !AppLanguage.isRussian {
            return count == 1 ? "1 item" : "\(count) items"
        }
        return "\(count) \(russianPlural(count, one: "запись", few: "записи", many: "записей"))"
    }

    static func fileCount(_ count: Int) -> String {
        if !AppLanguage.isRussian {
            return count == 1 ? "1 file" : "\(count) files"
        }
        return "\(count) \(russianPlural(count, one: "файл", few: "файла", many: "файлов"))"
    }

    static func charCount(_ count: Int) -> String {
        if !AppLanguage.isRussian {
            return "\(count) chars"
        }
        return "\(count) симв."
    }

    static func lineCount(_ count: Int) -> String {
        if !AppLanguage.isRussian {
            return "\(count) lines"
        }
        return "\(count) \(russianPlural(count, one: "строка", few: "строки", many: "строк"))"
    }

    static func russianPlural(_ n: Int, one: String, few: String, many: String) -> String {
        let mod100 = abs(n) % 100
        let mod10 = abs(n) % 10
        if mod100 >= 11 && mod100 <= 19 { return many }
        if mod10 == 1 { return one }
        if mod10 >= 2 && mod10 <= 4 { return few }
        return many
    }

    static func formatRelativeTime(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 {
            return t("только что", "just now")
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return AppLanguage.isRussian ? "\(minutes) мин назад" : "\(minutes) min ago"
        }
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) {
            return AppLanguage.isRussian
                ? "сегодня, \(timeFormatter.string(from: date))"
                : "today, \(timeFormatter.string(from: date))"
        }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now),
           cal.isDate(date, inSameDayAs: yesterday) {
            return AppLanguage.isRussian
                ? "вчера, \(timeFormatter.string(from: date))"
                : "yesterday, \(timeFormatter.string(from: date))"
        }
        return dayTimeFormatter.string(from: date)
    }

    private static var timeFormatter: DateFormatter {
        AppLanguage.isRussian ? ruTimeFormatter : enTimeFormatter
    }

    private static var dayTimeFormatter: DateFormatter {
        AppLanguage.isRussian ? ruDayTimeFormatter : enDayTimeFormatter
    }

    private static let ruTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let enTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let ruDayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMM, HH:mm"
        return f
    }()

    private static let enDayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "d MMM, HH:mm"
        return f
    }()
}
