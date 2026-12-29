import SwiftUI
import AVKit
import CoreBluetooth

struct ReferenceAirPlayButton: View {
    static let outputLabelHeight: CGFloat = 18
    var opacity: Double = 0.72
    var outputLabelAlignment: HorizontalAlignment = .center
    var onOutputNameVisibilityChange: ((Bool) -> Void)? = nil
    @State private var route = ReferenceAudioOutputRoute()
    @State private var center: CGPoint?
    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(\.playerVisualsActive) private var visualsActive
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.nowPlayingControlScale) private var controlScale

    private var isVisible: Bool { visualsActive && scenePhase == .active }

    var body: some View {
        let s = controlScale
        let scheme = center.flatMap { geometry?.scheme(at: $0) } ?? .dark
        let ink: UIColor = scheme == .dark ? .white : .black
        ReferenceAirPlayRoutePicker(tint: ink.withAlphaComponent(route.symbol == nil ? opacity : 0), scheme: scheme)
            .scaleEffect(1.12 * s)
            .overlay {
                if let symbol = route.symbol {
                    Image(systemName: symbol)
                        .resizable()
                        .scaledToFit()
                        .frame(width: (70.0 / 3) * s, height: (53.0 / 3) * s)
                        .foregroundStyle(Color(uiColor: ink).opacity(opacity))
                        .allowsHitTesting(false)
                }
            }
            .blendMode(scheme == .dark ? .plusLighter : .normal)
            .overlay(alignment: Alignment(horizontal: outputLabelAlignment, vertical: .top)) {
                if route.output.isExternal {
                    Text(route.output.name)
                        .font(.system(size: 13 * s, weight: .semibold))
                        .foregroundStyle(Color(uiColor: ink).opacity(opacity))
                        .blendMode(scheme == .dark ? .plusLighter : .normal)
                        .lineLimit(1)
                        .frame(
                            width: 180 * s,
                            height: Self.outputLabelHeight * s,
                            alignment: Alignment(horizontal: outputLabelAlignment, vertical: .center)
                        )
                        .offset(x: outputLabelAlignment == .leading ? 10 * s : 0, y: 44 * s)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        .onGeometryChange(for: CGPoint.self) { proxy in
            let frame = proxy.frame(in: .named(NowPlayingContentCoordinateSpace.name))
            return CGPoint(x: frame.midX, y: frame.midY)
        } action: { center = $0 }
        .onAppear { route.setActive(isVisible) }
        .onChange(of: isVisible) { _, visible in route.setActive(visible) }
        .onChange(of: route.output.isExternal, initial: true) { _, isExternal in
            onOutputNameVisibilityChange?(isExternal)
        }
        .onDisappear { route.setActive(false) }
        .accessibilityLabel("音频输出")
        .accessibilityValue(route.output.name)
        .accessibilityHint("选择播放设备")
    }
}

struct ReferenceAudioOutput {
    let name: String
    let isAirPlay: Bool
    let isExternal: Bool
    let isSingleBluetoothOutput: Bool

    init(outputs: [(port: AVAudioSession.Port, name: String)]) {
        name = outputs.map(\.name).filter { !$0.isEmpty }.joined(separator: "，")
        isSingleBluetoothOutput = outputs.count == 1 && [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains(outputs[0].port)
        isAirPlay = outputs.contains { $0.port == .airPlay }
        isExternal = outputs.contains { $0.port != .builtInSpeaker && $0.port != .builtInReceiver }
    }
}

enum HeadphoneModelSymbol {
    static func symbol(for model: String) -> String? {
        switch model.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "A1523", "A1722", "A2032", "A2031": return "airpods"
        case "A2565", "A2564", "A3053", "A3050", "A3054", "A3056", "A3055", "A3057",
             "A3439", "A3440", "A3441", "A3531", "A3532", "A3533": return "airpods.gen3"
        case "A2084", "A2083", "A2931", "A2699", "A2698", "A3047", "A3048", "A3049",
             "A3063", "A3064", "A3065": return "airpodspro"
        case "A2096", "A3184", "A3454": return "airpodsmax"
        default: return nil
        }
    }
}

private final class RouteObserverToken: @unchecked Sendable {
    let token: NSObjectProtocol
    init(_ token: NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}

@MainActor @Observable
final class ReferenceAudioOutputRoute {
    private(set) var output = ReferenceAudioOutput(outputs: [])
    private(set) var symbol: String?
    @ObservationIgnored private var routeObserver: RouteObserverToken?
    @ObservationIgnored private var routeRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var routeRefreshGeneration = 0
    @ObservationIgnored private var routeID = ""
    @ObservationIgnored private var identifiedRoute = false
    @ObservationIgnored private var bluetoothReader: BluetoothModelReader?

    private func ensureBluetoothReader() -> BluetoothModelReader {
        if let bluetoothReader { return bluetoothReader }
        let reader = BluetoothModelReader { [weak self] routeID, symbol, identified in
            Task { @MainActor [weak self] in
                guard let self, self.routeObserver != nil, self.routeID == routeID else { return }
                self.identifiedRoute = identified
                self.symbol = symbol
            }
        }
        bluetoothReader = reader
        return reader
    }

    func setActive(_ active: Bool) {
        if active {
            guard routeObserver == nil else { return }
            let token = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            routeObserver = RouteObserverToken(token)
            refresh()
        } else if routeObserver != nil {
            routeObserver = nil
            routeRefreshTask?.cancel()
            routeRefreshTask = nil
            bluetoothReader?.stop()
        }
    }

    isolated deinit {
        routeObserver = nil
        routeRefreshTask?.cancel()
        bluetoothReader?.stop()
    }

    private struct RouteSnapshot: Sendable {
        let outputs: [(port: AVAudioSession.Port, name: String)]
        let routeID: String
    }

    @concurrent
    private static func readCurrentRoute() async -> RouteSnapshot {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return RouteSnapshot(
            outputs: outputs.map { ($0.portType, $0.portName) },
            routeID: outputs.map(\.uid).joined(separator: "|")
        )
    }

    private func refresh() {
        guard routeObserver != nil else { return }
        routeRefreshTask?.cancel()
        routeRefreshGeneration &+= 1
        let generation = routeRefreshGeneration
        routeRefreshTask = Task { [weak self] in
            let snapshot = await Self.readCurrentRoute()
            guard let self, !Task.isCancelled,
                  self.routeObserver != nil,
                  self.routeRefreshGeneration == generation else { return }
            self.applyRouteSnapshot(snapshot)
        }
    }

    private func applyRouteSnapshot(_ snapshot: RouteSnapshot) {
        guard routeObserver != nil else { return }
        let outputs = snapshot.outputs
        output = ReferenceAudioOutput(outputs: outputs)
        let newID = snapshot.routeID
        let bluetooth = output.isSingleBluetoothOutput
        if newID != routeID {
            routeID = newID
            identifiedRoute = false
            symbol = bluetooth || outputs.contains(where: { $0.port == .headphones }) ? "headphones" : nil
            bluetoothReader?.resetRoute()
        }
        let bluetoothName = bluetooth ? outputs[0].name : nil
        guard let bluetoothName, !identifiedRoute else { return }
        ensureBluetoothReader().identify(routeID: newID, bluetoothName: bluetoothName)
    }
}

private final class BluetoothModelReader: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "FrontAM.BluetoothModelDiscovery", qos: .utility)
    private let informationService = CBUUID(string: "180A")
    private let modelCharacteristic = CBUUID(string: "2A24")
    private let onResult: @Sendable (String, String?, Bool) -> Void
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var timeoutWorkItem: DispatchWorkItem?
    private var activeRouteID = ""
    private var bluetoothName: String?
    private var symbols: [UUID: String] = [:]
    private var candidates: [CBPeripheral] = []
    private var resolvedSymbols = Set<String>()
    private var nextIdentificationAttempt = ContinuousClock.now
    private var identifiedRoute = false
    private var isActive = false

    init(onResult: @escaping @Sendable (String, String?, Bool) -> Void) {
        self.onResult = onResult
        super.init()
    }

    func resetRoute() {
        queue.async { [self] in
            endRead()
            activeRouteID = ""
            bluetoothName = nil
            identifiedRoute = false
            nextIdentificationAttempt = .now
        }
    }

    func stop() {
        queue.async { [self] in
            isActive = false
            endRead()
            central = nil
        }
    }

    func identify(routeID: String, bluetoothName: String) {
        queue.async { [self] in
            isActive = true
            if activeRouteID != routeID {
                endRead()
                activeRouteID = routeID
                identifiedRoute = false
                nextIdentificationAttempt = .now
            }
            self.bluetoothName = bluetoothName
            guard !identifiedRoute else { return }
            if central == nil {
                central = CBCentralManager(delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            } else {
                startLookupIfReady()
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central, isActive else { return }
        if central.state == .poweredOn {
            startLookupIfReady()
        } else {
            endRead()
            if bluetoothName != nil {
                onResult(activeRouteID, "headphones", false)
            }
        }
    }

    private func startLookupIfReady() {
        guard isActive, !identifiedRoute, .now >= nextIdentificationAttempt,
              let central, central.state == .poweredOn, let bluetoothName, peripheral == nil else { return }
        nextIdentificationAttempt = .now.advanced(by: .seconds(30))
        candidates = central.retrieveConnectedPeripherals(withServices: [informationService])
            .filter { $0.name == bluetoothName }
        resolvedSymbols.removeAll()
        guard !candidates.isEmpty else {
            onResult(activeRouteID, "headphones", false)
            return
        }
        readNext()
    }

    private func readNext() {
        guard isActive else { return }
        guard let candidate = candidates.first else {
            let identified = resolvedSymbols.count == 1
            identifiedRoute = identified
            onResult(activeRouteID, identified ? resolvedSymbols.first : "headphones", identified)
            return
        }
        candidates.removeFirst()
        if let cached = symbols[candidate.identifier] {
            resolvedSymbols.insert(cached)
            readNext()
            return
        }
        peripheral = candidate
        candidate.delegate = self
        central?.connect(candidate)
        let workItem = DispatchWorkItem { [weak self] in
            self?.completeRead(symbol: nil)
        }
        timeoutWorkItem = workItem
        queue.asyncAfter(deadline: .now() + .seconds(10), execute: workItem)
    }

    private func completeRead(symbol: String?) {
        if let symbol { resolvedSymbols.insert(symbol) }
        releasePeripheral()
        readNext()
    }

    private func isCurrent(_ candidate: CBPeripheral) -> Bool {
        isActive && peripheral === candidate
    }

    private func endRead() {
        candidates.removeAll()
        resolvedSymbols.removeAll()
        releasePeripheral()
    }

    private func releasePeripheral() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        if let peripheral {
            peripheral.delegate = nil
            central?.cancelPeripheralConnection(peripheral)
        }
        peripheral = nil
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, isCurrent(peripheral) else { return }
        peripheral.discoverServices([informationService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if central === self.central, isCurrent(peripheral) { completeRead(symbol: nil) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard isCurrent(peripheral) else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == informationService }) else {
            completeRead(symbol: nil)
            return
        }
        peripheral.discoverCharacteristics([modelCharacteristic], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard isCurrent(peripheral) else { return }
        guard error == nil, let field = service.characteristics?.first(where: { $0.uuid == modelCharacteristic && $0.properties.contains(.read) }) else {
            completeRead(symbol: nil)
            return
        }
        peripheral.readValue(for: field)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard isCurrent(peripheral), characteristic.uuid == modelCharacteristic else { return }
        if error == nil, let data = characteristic.value, let model = String(data: data, encoding: .utf8), !model.isEmpty {
            let resolved = HeadphoneModelSymbol.symbol(for: model) ?? "headphones"
            symbols[peripheral.identifier] = resolved
            completeRead(symbol: resolved)
        } else {
            completeRead(symbol: nil)
        }
    }
}

private struct ReferenceAirPlayRoutePicker: UIViewRepresentable {
    let tint: UIColor
    let scheme: ColorScheme

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        picker.overrideUserInterfaceStyle = UIUserInterfaceStyle(scheme)
        picker.tintColor = tint
        picker.activeTintColor = tint
    }
}
