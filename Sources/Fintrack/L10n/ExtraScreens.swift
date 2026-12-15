// Mac-only interface strings for the Dashboard, sidebar, Settings, Converter, menus.
// Keys are the English text; reuse the web keys (Strings.generated.swift) whenever the wording is the same.

extension L10n {
    static let extraScreensRU: [String: L10nEntry] = [
        "Expanded": .text("Развёрнуто"),
        "Collapsed": .text("Свёрнуто"),
        "A full backup. The web app can import it.": .text("Полная резервная копия. Её можно импортировать в веб-версию."),
        "Couldn’t save the file": .text("Не удалось сохранить файл"),
        // Menus
        "Settings…": .text("Настройки…"),
        "Go": .text("Переход"),

        // Window
        "Couldn’t save your data": .text("Не удалось сохранить данные"),
        "Problem reading your data": .text("Не удалось прочитать данные"),
        "OK": .text("ОК"),
        "Close window": .text("Закрыть окно"),
        "Minimize, unavailable in full screen": .text("Свернуть, недоступно в полноэкранном режиме"),
        "Exit full screen": .text("Выйти из полноэкранного режима"),

        // Dashboard
        "Add the cash, cards and savings you have, then press ⌘N whenever you spend or get paid.":
            .text("Добавьте наличные, карты и сбережения, а затем нажимайте ⌘N, когда тратите или получаете деньги."),

        // Settings
        "Personal finance for macOS": .text("Личные финансы для macOS"),
        "Budgets, goals and a converter that trusts your rates. Built with SwiftUI and Liquid Glass; the web app shares the same file.":
            .text("Бюджеты, цели и конвертер, который доверяет вашим курсам. Сделано на SwiftUI и Liquid Glass; веб-версия работает с тем же файлом."),

        // Converter
        "Keep my rates": .text("Оставить мои курсы"),
        "Enter a rate above 0. The saved rate was kept.": .text("Введите курс больше 0. Сохранённый курс не изменился."),
    ]

    static let extraScreensUZ: [String: L10nEntry] = [
        "Expanded": .text("Ochiq"),
        "Collapsed": .text("Yopiq"),
        "A full backup. The web app can import it.": .text("Toʻliq zaxira nusxa. Uni veb-versiyaga import qilish mumkin."),
        "Couldn’t save the file": .text("Faylni saqlab boʻlmadi"),
        // Menus
        "Settings…": .text("Sozlamalar…"),
        "Go": .text("Oʻtish"),

        // Window
        "Couldn’t save your data": .text("Maʼlumotlarni saqlab boʻlmadi"),
        "Problem reading your data": .text("Maʼlumotlarni oʻqib boʻlmadi"),
        "OK": .text("OK"),
        "Close window": .text("Oynani yopish"),
        "Minimize, unavailable in full screen": .text("Yigʻish, toʻliq ekran rejimida mavjud emas"),
        "Exit full screen": .text("Toʻliq ekran rejimidan chiqish"),

        // Dashboard
        "Add the cash, cards and savings you have, then press ⌘N whenever you spend or get paid.":
            .text("Naqd pul, kartalar va jamgʻarmalaringizni qoʻshing, keyin har safar pul sarflaganingizda yoki olganingizda ⌘N tugmalarini bosing."),

        // Settings
        "Personal finance for macOS": .text("macOS uchun shaxsiy moliya"),
        "Budgets, goals and a converter that trusts your rates. Built with SwiftUI and Liquid Glass; the web app shares the same file.":
            .text("Byudjetlar, maqsadlar va siz belgilagan kurslarga tayanadigan konvertor. SwiftUI va Liquid Glass asosida yaratilgan; veb-ilova xuddi shu fayldan foydalanadi."),

        // Converter
        "Keep my rates": .text("Kurslarimni qoldirish"),
        "Enter a rate above 0. The saved rate was kept.": .text("0 dan katta kurs kiriting. Saqlangan kurs oʻzgarmadi."),
    ]
}
