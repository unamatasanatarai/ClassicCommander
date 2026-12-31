import Foundation

/// The language of menus, Options and dialogs (Options → General → Language).
public enum AppLanguage: String, Codable, CaseIterable {
    case english = "en"
    case polish = "pl"

    /// Each language by its own name, so it can be found whatever language is on now.
    public var label: String { self == .english ? "English" : "Polski" }
}

/// Translations keyed by the English text. English is the source: a text without a translation
/// stays English, so a missing entry never shows a blank or a key.
public enum L10n {
    /// The language in use; the app sets it from the saved settings.
    public static var language: AppLanguage = .english

    /// `english` in the current language.
    public static func tr(_ english: String) -> String {
        tr(english, in: language)
    }

    public static func tr(_ english: String, in language: AppLanguage) -> String {
        guard language == .polish else { return english }
        if let exact = polish[english] { return exact }
        // ". <default>": the separator as it is, the mark translated.
        if english.hasSuffix(" <default>"), let mark = polish["<default>"] {
            return tr(String(english.dropLast(" <default>".count)), in: language) + " " + mark
        }
        // "Copy…" and "Copy" share one entry; so do "Name:" and "Name".
        for suffix in ["…", ":"] where english.hasSuffix(suffix) {
            if let base = polish[String(english.dropLast())] { return base + suffix }
        }
        return english
    }

    /// Polish. Menus, Options and the common dialog words; longer help texts stay English for now.
    static let polish: [String: String] = [
        // Buttons and common words
        "OK": "OK", "Cancel": "Anuluj", "Apply": "Zastosuj", "Close": "Zamknij", "Save": "Zapisz",
        "Delete": "Usuń", "Copy": "Kopiuj", "Move": "Przenieś", "Rename": "Zmień nazwę", "Skip": "Pomiń",
        "Overwrite": "Nadpisz", "With": "Plikiem", "Replace": "Zastąp", "Connect": "Połącz", "Disconnect": "Rozłącz",
        "Export": "Eksportuj", "Import": "Importuj", "Edit": "Edytuj", "View": "Podgląd", "Open": "Otwórz",
        "New": "Nowy", "Search": "Szukaj", "Help": "Pomoc", "Queue (^2)": "Kolejka (^2)", "Unpack": "Rozpakuj",
        "Move to Trash": "Przenieś do Kosza", "Delete Permanently": "Usuń trwale", "Trust": "Zaufaj",
        "Schemes": "Schematy", "None": "Brak", "Space": "Spacja",
        "Search settings": "Szukaj ustawień", "No setting matches.": "Żadne ustawienie nie pasuje.",
        "NewFolder": "NowyKatalog", "FTP Disconnect": "Rozłącz FTP",
        // Menus
        "About ClassicCommander": "O programie ClassicCommander", "Preferences": "Preferencje",
        "Hide ClassicCommander": "Ukryj ClassicCommander", "Hide Others": "Ukryj pozostałe", "Show All": "Pokaż wszystkie",
        "Quit ClassicCommander": "Zakończ ClassicCommander", "Undo": "Cofnij", "Redo": "Powtórz", "Cut": "Wytnij",
        "Paste": "Wklej", "Select All": "Zaznacz wszystko", "Window": "Okno", "Open Window": "Otwórz okno",
        "Close Window": "Zamknij okno", "Close Tab": "Zamknij kartę", "Minimize": "Minimalizuj", "Zoom": "Powiększ",
        "Select": "Zaznacz", "Commands": "Polecenia", "Net": "Sieć", "Show": "Pokaż",
        "Install Command Line Tool": "Zainstaluj narzędzie wiersza poleceń",
        "Uninstall Command Line Tool": "Odinstaluj narzędzie wiersza poleceń",
        "UI Debug Palette": "Paleta debugowania UI", "UI Debug Palette…": "Paleta debugowania UI…",
        "Find Files": "Szukaj plików", "Synchronize Directories": "Synchronizuj katalogi", "Open Terminal Here": "Otwórz terminal tutaj",
        "Open in Finder": "Otwórz w Finderze", "Multi-Rename Tool": "Narzędzie wielokrotnej zmiany nazw", "Pack": "Spakuj",
        "Change Attributes": "Zmień atrybuty", "FTP Connect": "Połącz z FTP", "FTP New Connection": "Nowe połączenie FTP",
        "Queue": "Kolejka", "Sort by Name": "Sortuj według nazwy", "Sort by Extension": "Sortuj według rozszerzenia",
        "Sort by Date/Time": "Sortuj według daty/czasu", "Sort by Size": "Sortuj według rozmiaru", "Unsorted": "Bez sortowania",
        "Reverse Order": "Odwrotna kolejność", "All Files": "Wszystkie pliki", "Programs": "Programy", "Custom Filter": "Własny filtr",
        "Hidden Files": "Ukryte pliki", "Function Key Buttons": "Przyciski klawiszy funkcyjnych", "Command Line": "Wiersz poleceń",
        "[Brackets] Around Folders": "[Nawiasy] wokół katalogów", "Command Browser": "Przeglądarka poleceń",
        "Command History": "Historia poleceń", "history": "historia",
        "Enter command, cm_ / em_ command, or path…": "Wpisz polecenie, polecenie cm_ / em_ lub ścieżkę…", "Quick Filter": "Szybki filtr", "Refresh": "Odśwież", "Swap Panels": "Zamień panele",
        "Select Group": "Zaznacz grupę", "Unselect Group": "Odznacz grupę", "Unselect All": "Odznacz wszystko",
        "Invert Selection": "Odwróć zaznaczenie", "Select All with Same Extension": "Zaznacz wszystkie z takim samym rozszerzeniem",
        "Unselect All with Same Extension": "Odznacz wszystkie z takim samym rozszerzeniem", "Restore Selection": "Przywróć zaznaczenie",
        "Show Selected Only": "Pokaż tylko zaznaczone", "Copy Names to Clipboard": "Kopiuj nazwy do schowka",
        "Copy Names with Path to Clipboard": "Kopiuj nazwy ze ścieżką do schowka",
        "Copy Names with All Details to Clipboard": "Kopiuj do schowka z wszystkimi detalami",
        "Copy Names with Path and All Details to Clipboard": "Kopiuj do schowka ze ścieżką i detalami",
        "Compare Directories (Newer and Missing)": "Porównaj katalogi (nowsze i brakujące)",
        "Compare Directories (Size and Missing)": "Porównaj katalogi (rozmiar i brakujące)",
        "Show Same and Different Files": "Pokaż takie same i różne pliki",
        "Select New, Hide Same Files": "Zaznacz nowe, ukryj takie same pliki",
        // Options pages and sections
        "Options": "Konfiguracja", "General": "Ogólne", "Panels": "Panele", "Selection & Mouse": "Zaznaczanie i mysz",
        "Quick Search": "Szybkie wyszukiwanie", "Operations": "Operacje", "Appearance": "Wygląd", "Shortcuts": "Skróty",
        "Formats": "Formaty", "FTP": "FTP", "Confirmations": "Potwierdzenia", "Language": "Język",
        "Show ClassicCommander in": "Pokaż ClassicCommander w", "Finder": "Finder", "External Apps": "Aplikacje zewnętrzne",
        "Dock and menu bar": "Docku i pasku menu", "Dock only": "Tylko w Docku", "Menu bar only": "Tylko na pasku menu",
        "Terminal": "Terminal", "Arguments": "Argumenty", "Editor": "Edytor", "Files": "Pliki", "Layout": "Układ",
        "Refresh Automatically": "Odświeżaj automatycznie", "Select by Mask": "Zaznaczanie maską", "Mouse": "Mysz",
        "Start Quick Search With": "Rozpocznij szybkie wyszukiwanie przez", "Matching": "Dopasowanie",
        "Copy & Move": "Kopiowanie i przenoszenie", "FTP & SFTP Transfers": "Transfery FTP i SFTP", "Scheme": "Schemat",
        "Preview": "Podgląd", "Left panel": "Lewy panel", "Right panel": "Prawy panel",
        "Show hidden files": "Pokaż ukryte pliki", "Show square brackets around folder names": "Pokaż nawiasy kwadratowe wokół nazw katalogów",
        "Always show the tab bar, even with one tab": "Zawsze pokazuj pasek kart, nawet przy jednej karcie",
        "Show function key buttons (Copy, Move, NewFolder, Delete)": "Pokaż przyciski klawiszy funkcyjnych (Kopiuj, Przenieś, NowyKatalog, Usuń)",
        "Space calculates the size of folders": "Spacja oblicza rozmiar katalogów",
        "Space moves the cursor down after selecting": "Spacja przesuwa kursor w dół po zaznaczeniu",
        "Hide the files that were not selected": "Ukryj pliki, które nie zostały zaznaczone",
        "Select / deselect by mask includes folders": "Zaznaczanie / odznaczanie maską obejmuje katalogi",
        "Rename preselects the extension too": "Zmiana nazwy zaznacza też rozszerzenie",
        "Show exact byte counts in copy dialogs and the queue": "Pokaż dokładną liczbę bajtów w oknach kopiowania i kolejce",
        "Filter files by default (hide non-matching names)": "Domyślnie filtruj pliki (ukryj niepasujące nazwy)",
        "Total open transfers": "Wszystkich otwartych transferów", "Max uploads": "Maks. wysyłanych", "Max downloads": "Maks. pobieranych",
        "Local copies at once": "Lokalnych kopii naraz", "Open FTP Connection Manager": "Otwórz menedżera połączeń FTP",
        // Formats page
        "Date and Time": "Data i czas", "Numbers": "Liczby", "Separators": "Separatory",
        "Use the 12-hour clock (AM/PM)": "Użyj formatu 12-godzinnego AM/PM",
        "Date separator": "Separator daty", "Time separator": "Separator czasu",
        "Date format": "Format daty", "Date": "Data", "Time": "Czas", "Thousands": "Tysiące", "Decimal": "Dziesiętne",
        "<default>": "<domyślne>",
        "Sample": "Przykład", "Language of menus and dialogs": "Język menu i okien dialogowych",
        // FTP page
        "Retries": "Ponowne próby", "Connections": "Połączenia", "Active (PORT) Mode": "Tryb aktywny (PORT)",
        "Interrupted Transfers": "Przerwane transfery", "Log": "Log",
        "Retries when the server is busy or the connection drops": "Ilość ponownych prób, gdy serwer FTP jest zajęty",
        "Delay between retries (seconds)": "Opóźnienie pomiędzy ponownymi próbami (sekund)",
        "Default transfer mode": "Domyślny tryb przesyłania", "Open new connections": "Otwórz nowe połączenia",
        "In the active panel": "w aktywnym panelu", "In a new tab of the active panel": "w nowej karcie aktywnego panelu",
        "Write a log file": "Twórz plik log", "Use passive mode for new connections": "Używaj domyślnie trybu pasywnego",
        "Use only ports in this range": "Używaj tylko portów z zakresu", "Tell the server this address (IP or host name)": "Adres zewnętrzny (IP/DNS)",
        "Resume a transfer automatically when no data arrives for": "Autom. podejmij przerwany transfer, gdy nie odebr. danych przez",
        "seconds": "sekund", "Binary (all files, safe default)": "Binarnie (wszystkie pliki, bezpiecznie)",
        "Text (ASCII line-ending conversion)": "Tekstowo (konwersja końców linii ASCII)", "Automatic (text for .txt, .html, … binary otherwise)": "Automatycznie (tekst dla .txt, .html, … inne binarnie)",
        // Confirmations page
        "Confirm Before": "Potwierdź przed", "Moving files to the Trash": "Przenoszeniem plików do Kosza",
        "Deleting permanently (and on servers)": "Usuwaniem trwałym (i na serwerach)", "Deleting folders that are not empty": "Usuwaniem niepustych katalogów",
        "Overwriting files": "Nadpisywaniem plików", "Overwriting or deleting read-only files": "Nadpisywaniem/usuwaniem plików tylko do odczytu",
        "Overwriting or deleting hidden files": "Nadpisywaniem/usuwaniem plików ukrytych",
        "Drag and drop (copying files with the mouse)": "Przeciągnij i Upuść (kopiowanie plików za pomocą myszy)",
        "Quitting with ⌘Q (press it twice)": "Zamknięciem programu ⌘Q (naciśnij dwa razy)",
        // Questions
        "Delete permanently": "Usuń trwale", "Delete on server": "Usuń na serwerze", "Target file exists": "Plik docelowy istnieje",
        "Not empty": "Niepusty", "Read-only": "Tylko do odczytu", "Hidden": "Ukryty",
    ]
}
