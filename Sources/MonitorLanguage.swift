import Foundation

enum MonitorLanguage: String, CaseIterable, Identifiable {
    case russian = "ru"
    case english = "en"
    case swedish = "sv"

    var id: Self { self }

    var nativeName: String {
        switch self {
        case .russian: "Русский"
        case .english: "English"
        case .swedish: "Svenska"
        }
    }

    var locale: Locale {
        switch self {
        case .russian: Locale(identifier: "ru_RU")
        case .english: Locale(identifier: "en_US")
        case .swedish: Locale(identifier: "sv_SE")
        }
    }

    func text(_ message: MonitorText, _ arguments: CVarArg...) -> String {
        let translation: String
        switch self {
        case .russian: translation = message.russian
        case .english: translation = message.english
        case .swedish: translation = message.swedish
        }
        return arguments.isEmpty ? translation : String(format: translation, locale: locale, arguments: arguments)
    }

    func bytes(_ value: UInt64?) -> String {
        guard let value else { return "—" }
        return binarySize(Double(value))
    }

    func speed(_ value: Double?) -> String {
        guard let value else { return "—" }
        return text(.perSecond, binarySize(value))
    }

    func percent(_ value: Double?, digits: Int = 0) -> String {
        guard let value else { return "—" }
        return value.formatted(.percent.precision(.fractionLength(digits)).locale(locale))
    }

    func decimal(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    func watts(_ value: Double?) -> String {
        guard let value else { return "—" }
        return text(.wattsValue, decimal(value, digits: 2))
    }

    func processName(_ name: String, pid: Int32) -> String {
        name.isEmpty ? text(.unnamedProcess, String(pid)) : name
    }

    private func binarySize(_ value: Double) -> String {
        let units = self == .russian ? ["Б", "КиБ", "МиБ", "ГиБ", "ТиБ"] : ["B", "KiB", "MiB", "GiB", "TiB"]
        var size = value
        var unit = 0
        while size >= 1024 && unit < units.count - 1 {
            unit += 1
            size /= 1024
        }
        let digits = unit == 0 ? 0 : 1
        return size.formatted(.number.precision(.fractionLength(0...digits)).locale(locale)) + " " + units[unit]
    }
}

struct MonitorText: Sendable {
    let russian: String
    let english: String
    let swedish: String

    private init(_ russian: String, _ english: String, _ swedish: String) {
        self.russian = russian
        self.english = english
        self.swedish = swedish
    }

    static let appName = Self("Pulse", "Pulse", "Pulse")
    static let windowTitle = Self("Pulse — Системный монитор", "Pulse — System Monitor", "Pulse — Systemövervakare")
    static let performance = Self("Производительность", "Performance", "Prestanda")
    static let resources = Self("Ресурсы", "Resources", "Resurser")
    static let energy = Self("Энергия", "Energy", "Energi")
    static let language = Self("Язык", "Language", "Språk")
    static let interfaceLanguage = Self("Язык интерфейса", "Interface language", "Gränssnittsspråk")
    static let samplingInterval = Self("Шаг 1 с", "1 s interval", "Intervall 1 s")
    static let devices = Self("Устройства", "Devices", "Enheter")
    static let processor = Self("Процессор", "Processor", "Processor")
    static let memory = Self("Память", "Memory", "Minne")
    static let disks = Self("Диски", "Disks", "Diskar")
    static let network = Self("Сеть", "Network", "Nätverk")
    static let graphics = Self("Графика", "Graphics", "Grafik")
    static let cpu = Self("CPU", "CPU", "CPU")
    static let gpu = Self("GPU", "GPU", "GPU")
    static let allCores = Self("Все ядра", "All cores", "Alla kärnor")
    static let total = Self("Суммарно", "Total", "Totalt")
    static let processes = Self("Процессы", "Processes", "Processer")
    static let processCount = Self("Процессов", "Processes", "Processer")
    static let cpuProcesses = Self("Процессы по CPU", "Processes by CPU usage", "Processer efter CPU-belastning")
    static let memoryProcesses = Self("Процессы по памяти", "Processes by memory usage", "Processer efter minnesanvändning")
    static let diskProcesses = Self("Процессы по дисковой активности", "Processes by disk activity", "Processer efter diskaktivitet")
    static let networkProcesses = Self("Процессы по сетевой активности", "Processes by network activity", "Processer efter nätverksaktivitet")
    static let gpuProcesses = Self("Процессы по GPU", "Processes by GPU usage", "Processer efter GPU-belastning")
    static let perCore = Self("Загрузка по ядрам", "Utilization by core", "Belastning per kärna")
    static let core = Self("Ядро %@", "Core %@", "Kärna %@")
    static let minuteAxis = Self("60 с", "60 s", "60 s")
    static let twelveHourAxis = Self("12 ч", "12 h", "12 tim")
    static let now = Self("Сейчас", "Now", "Nu")
    static let dataView = Self("Вид данных %@", "%@ view", "Vy: %@")
    static let cpuUsageHelp = Self("100% соответствует полной загрузке всех логических ядер CPU.", "100% represents full utilization of all logical CPU cores.", "100 % motsvarar full belastning på alla logiska processorkärnor.")
    static let gpuUnavailable = Self("Драйвер не предоставил данные GPU по процессам", "The driver did not provide per-process GPU data.", "Drivrutinen gav inga GPU-data per process.")
    static let gpuUsageHelp = Self("GPU-время процесса за интервал измерения. При параллельной работе показатель может превысить 100%.", "GPU time for the process during the sampling interval. With parallel work this can exceed 100%.", "Processens GPU-tid under mätintervallet. Vid parallellt arbete kan värdet överstiga 100 %.")
    static let ram = Self("ОЗУ", "RAM", "RAM")
    static let share = Self("Доля", "Share", "Andel")
    static let memoryUsageHelp = Self("Память, учтённая macOS за процессом, и её доля от установленной ОЗУ", "Memory attributed to the process by macOS and its share of installed RAM.", "Minne som macOS tillskriver processen och dess andel av installerat RAM.")
    static let diskRead = Self("Чтение", "Read", "Läsning")
    static let diskWrite = Self("Запись", "Write", "Skrivning")
    static let diskSortHelp = Self("Сортировка по сумме скоростей чтения и записи", "Sorted by combined read and write throughput.", "Sorterat efter sammanlagd läs- och skrivhastighet.")
    static let receive = Self("Приём", "Receive", "Mottagning")
    static let send = Self("Отправка", "Send", "Sändning")
    static let transmit = Self("Передача", "Send", "Sändning")
    static let networkUnavailable = Self("Сетевые данные по процессам недоступны", "Per-process network data is unavailable.", "Nätverksdata per process är inte tillgängliga.")
    static let networkSortHelp = Self("Сортировка по сумме скоростей приёма и отправки", "Sorted by combined receive and send throughput.", "Sorterat efter sammanlagd mottagnings- och sändningshastighet.")
    static let readingsUnavailable = Self("Показания процессов недоступны", "Process readings are unavailable.", "Processmätvärden är inte tillgängliga.")
    static let processName = Self("Имя процесса", "Process name", "Processnamn")
    static let unnamedProcess = Self("Процесс %@", "Process %@", "Process %@")
    static let noActiveProcesses = Self("Активных процессов не обнаружено", "No active processes found.", "Inga aktiva processer hittades.")
    static let samplingProcesses = Self("Измеряю загрузку процессов…", "Measuring process activity…", "Mäter processaktivitet…")
    static let resourceHistory = Self("История ресурсов", "Resource history", "Resurshistorik")
    static let lastMinute = Self("Последние 60 секунд", "Last 60 seconds", "Senaste 60 sekunderna")
    static let minute = Self("60 секунд", "60 seconds", "60 sekunder")
    static let utilization = Self("Загрузка", "Utilization", "Belastning")
    static let memoryAndSwap = Self("Память и swap", "Memory and swap", "Minne och växlingsutrymme")
    static let swap = Self("Swap", "Swap", "Växlingsutrymme")
    static let networkTraffic = Self("Сетевой трафик", "Network traffic", "Nätverkstrafik")
    static let received = Self("Получено", "Received", "Mottaget")
    static let sent = Self("Отправлено", "Sent", "Skickat")
    static let sampling = Self("Собираю показания…", "Collecting readings…", "Samlar in mätvärden…")
    static let noReadings = Self("Нет доступных показаний", "No readings available.", "Inga mätvärden tillgängliga.")
    static let macProcessor = Self("Процессор Mac", "Mac processor", "Mac-processor")
    static let ramCapacity = Self("%@ оперативной памяти", "%@ of RAM", "%@ RAM")
    static let diskDetails = Self("Активность накопителей и ёмкость тома пользователя", "Drive activity and user volume capacity", "Diskaktivitet och användarvolymens kapacitet")
    static let networkDetails = Self("Трафик Wi‑Fi и Ethernet", "Wi‑Fi and Ethernet traffic", "Wi‑Fi- och Ethernet-trafik")
    static let graphicsProcessor = Self("Графический процессор", "Graphics processor", "Grafikprocessor")
    static let totalUtilization = Self("Общая загрузка", "Overall utilization", "Total belastning")
    static let memoryUsage = Self("Использование памяти", "Memory usage", "Minnesanvändning")
    static let readsAndWrites = Self("Чтение и запись", "Reads and writes", "Läsning och skrivning")
    static let sentAndReceived = Self("Приём и передача", "Receive and send", "Mottagning och sändning")
    static let cpuUtilization = Self("Загрузка CPU", "CPU utilization", "CPU-belastning")
    static let logicalCores = Self("Логических ядер", "Logical cores", "Logiska kärnor")
    static let physicalCores = Self("Физических ядер", "Physical cores", "Fysiska kärnor")
    static let uptime = Self("Время работы", "Uptime", "Drifttid")
    static let graphWindow = Self("Окно графика", "Chart window", "Diagramintervall")
    static let ramUsed = Self("ОЗУ занято", "RAM used", "RAM-användning")
    static let used = Self("Используется", "In use", "Används")
    static let wired = Self("Закреплено", "Wired", "Fast minne")
    static let compressed = Self("Сжато", "Compressed", "Komprimerat")
    static let fileCache = Self("Файловый кэш", "File cache", "Filcache")
    static let bytesRead = Self("Прочитано", "Bytes read", "Lästa byte")
    static let bytesWritten = Self("Записано", "Bytes written", "Skrivna byte")
    static let volumeFree = Self("Доступно на томе", "Free on volume", "Ledigt på volymen")
    static let volumeCapacity = Self("Ёмкость тома", "Volume capacity", "Volymkapacitet")
    static let totalReceived = Self("Всего получено", "Total received", "Totalt mottaget")
    static let totalSent = Self("Всего отправлено", "Total sent", "Totalt skickat")
    static let gpuUtilization = Self("Загрузка GPU", "GPU utilization", "GPU-belastning")
    static let rendering = Self("Рендеринг", "Rendering", "Rendering")
    static let tiling = Self("Разбиение на тайлы", "Tiling", "Plattindelning")
    static let daysAndTime = Self("%@ д %@", "%@d %@", "%@ d %@")
    static let perSecond = Self("%@/с", "%@/s", "%@/s")
    static let energyDescription = Self("Мощность CPU по процессам и заряд батареи", "CPU power by process and battery charge", "CPU-effekt per process och batteriladdning")
    static let processSearch = Self("Имя процесса или PID", "Process name or PID", "Processnamn eller PID")
    static let processSearchHelp = Self("Поиск по имени процесса или PID", "Search by process name or PID", "Sök efter processnamn eller PID")
    static let processPower = Self("CPU по процессам", "CPU power by process", "CPU-effekt per process")
    static let totalProcessPowerHelp = Self("Сумма мощности CPU, которую macOS учла за доступными процессами", "Total CPU power that macOS attributed to the available processes.", "Sammanlagd CPU-effekt som macOS har tillskrivit de tillgängliga processerna.")
    static let battery = Self("Батарея", "Battery", "Batteri")
    static let chargeHistory = Self("История заряда", "Charge history", "Laddningshistorik")
    static let twelveHours = Self("12 часов", "12 hours", "12 timmar")
    static let cpuWatts = Self("CPU · Вт", "CPU · W", "CPU · W")
    static let wattsValue = Self("%@ Вт", "%@ W", "%@ W")
    static let currentWattsHelp = Self("Средняя мощность CPU процесса за последний интервал измерения", "Average CPU power for this process over the last sampling interval.", "Processens genomsnittliga CPU-effekt under det senaste mätintervallet.")
    static let sessionEnergy = Self("За сеанс · мВт·ч", "Session · mWh", "Session · mWh")
    static let sessionEnergyHelp = Self("Энергия CPU, учтённая с момента запуска Pulse", "CPU energy recorded since Pulse started.", "CPU-energi som har registrerats sedan Pulse startades.")
    static let gpuEnergyHelp = Self("Загрузка GPU в процентах за последний интервал", "GPU utilization during the last sampling interval.", "GPU-belastning under det senaste mätintervallet.")
    static let preventsSleep = Self("Мешает сну", "Prevents sleep", "Hindrar vila")
    static let preventsSleepHelp = Self("У процесса есть активный системный запрос, препятствующий сну", "The process has an active request to prevent system sleep.", "Processen har en aktiv begäran om att hindra systemet från att gå i vila.")
    static let samplingEnergy = Self("Измеряю потребление процессов…", "Measuring process energy…", "Mäter processernas energianvändning…")
    static let energyUnavailable = Self("Счётчики энергии процессов недоступны на этом Mac", "Process energy counters are unavailable on this Mac.", "Energimätare per process är inte tillgängliga på den här datorn.")
    static let noMatchingProcesses = Self("Подходящих процессов нет", "No matching processes.", "Inga matchande processer.")
    static let yes = Self("Да", "Yes", "Ja")
    static let no = Self("Нет", "No", "Nej")
    static let batteryCharge = Self("Заряд батареи", "Battery charge", "Batteriladdning")
    static let onAdapter = Self("От адаптера", "On power adapter", "Med strömadapter")
    static let onBattery = Self("От батареи", "On battery", "Med batteri")
    static let noBattery = Self("Встроенная батарея недоступна", "Built-in battery unavailable.", "Inbyggt batteri är inte tillgängligt.")
    static let batteryCharged = Self("Батарея заряжена", "Battery fully charged", "Batteriet är fulladdat")
    static let notCharging = Self("Зарядка не идёт", "Not charging", "Laddas inte")
    static let estimatingTime = Self("Оценка времени уточняется", "Estimating time…", "Beräknar tid…")
    static let minutesValue = Self("%@ мин", "%@ min", "%@ min")
    static let hoursMinutes = Self("%@ ч %@ мин", "%@ h %@ min", "%@ tim %@ min")
    static let timeToFull = Self("До полного заряда %@", "Until fully charged: %@", "Till full laddning: %@")
    static let timeRemaining = Self("Осталось около %@", "About %@ remaining", "Cirka %@ kvar")
}
