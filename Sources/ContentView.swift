import SwiftUI
import CoreBluetooth

// MARK: - Bluetooth Manager pro čtení tepu
class HeartRateBluetoothManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var bpm: Int? = nil
    @Published var statusText: String = "Inicializuji Bluetooth..."
    @Published var deviceName: String = "Hledám senzor..."
    @Published var isConnected: Bool = false

    private var centralManager: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?

    // Standardní Bluetooth UUID pro Heart Rate službu a měření
    private let heartRateServiceUUID = CBUUID(string: "180D")
    private let heartRateMeasurementCharacteristicUUID = CBUUID(string: "2A37")

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    func startScanning() {
        guard centralManager.state == .poweredOn else {
            statusText = "Bluetooth není zapnuté"
            return
        }
        
        // 1. Nejprve zkontrolujeme už připojená systémová zařízení (např. AirPods / hodinky)
        let connected = centralManager.retrieveConnectedPeripherals(withServices: [heartRateServiceUUID])
        if let peripheral = connected.first {
            statusText = "Připojuji k připojenému zařízení..."
            connect(to: peripheral)
            return
        }

        // 2. Jinak spustíme aktivní skenování okolí
        statusText = "Skenuji Bluetooth HR senzory..."
        centralManager.scanForPeripherals(withServices: [heartRateServiceUUID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func connect(to peripheral: CBPeripheral) {
        centralManager.stopScan()
        connectedPeripheral = peripheral
        connectedPeripheral?.delegate = self
        deviceName = peripheral.name ?? "Neznámé BT zařízení"
        centralManager.connect(peripheral, options: nil)
    }

    // MARK: - CBCentralManagerDelegate
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            startScanning()
        case .poweredOff:
            statusText = "Bluetooth je vypnuté"
            isConnected = false
            bpm = nil
        case .unauthorized:
            statusText = "Chybí oprávnění pro Bluetooth"
        case .unsupported:
            statusText = "Zařízení nepodporuje BLE"
        default:
            statusText = "Čekám na stav Bluetooth..."
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        connect(to: peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        isConnected = true
        statusText = "Připojeno – hledám službu tepu..."
        peripheral.discoverServices([heartRateServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        bpm = nil
        statusText = "Odpojeno. Hledám znovu..."
        startScanning()
    }

    // MARK: - CBPeripheralDelegate
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services where service.uuid == heartRateServiceUUID {
            peripheral.discoverCharacteristics([heartRateMeasurementCharacteristicUUID], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        for characteristic in characteristics where characteristic.uuid == heartRateMeasurementCharacteristicUUID {
            statusText = "Čtu data v reálném čase"
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == heartRateMeasurementCharacteristicUUID,
              let data = characteristic.value else { return }
        
        let parsedBPM = parseHeartRate(from: data)
        DispatchQueue.main.async {
            self.bpm = parsedBPM
        }
    }

    // Dekódování standardního BLE Heart Rate paketu (8-bit i 16-bit)
    private func parseHeartRate(from data: Data) -> Int {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else { return 0 }
        
        let flags = bytes[0]
        let is16Bit = (flags & 0x01) != 0
        
        if is16Bit && bytes.count >= 3 {
            return Int(UInt16(bytes[1]) | (UInt16(bytes[2]) << 8))
        } else if bytes.count >= 2 {
            return Int(bytes[1])
        }
        return 0
    }
}

// MARK: - Hlavní uživatelské rozhraní
struct ContentView: View {
    @StateObject private var btManager = HeartRateBluetoothManager()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 36) {
                Text("AirPods Pro 3 Tep")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(.gray)

                // Kruhový ukazatel tepu
                ZStack {
                    Circle()
                        .fill(Color.red.opacity(btManager.isConnected ? 0.22 : 0.12))
                        .frame(width: 230, height: 230)

                    VStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 44))
                            .foregroundColor(.red)
                            .scaleEffect(btManager.bpm != nil ? 1.1 : 1.0)
                            .animation(.easeInOut(duration: 0.4).repeatForever(autoreverses: true), value: btManager.bpm)

                        if let currentBPM = btManager.bpm, currentBPM > 0 {
                            Text("\(currentBPM)")
                                .font(.system(size: 64, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                        } else {
                            Text("--")
                                .font(.system(size: 64, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                        }

                        Text("BPM")
                            .font(.headline)
                            .foregroundColor(.gray)
                    }
                }

                // Stavový box dole
                VStack(spacing: 8) {
                    Text(btManager.statusText)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(btManager.isConnected ? .green : .orange)
                        .multilineTextAlignment(.center)

                    Text("Zdroj: \(btManager.deviceName)")
                        .font(.caption)
                        .foregroundColor(.gray)
                    
                    Button(action: {
                        btManager.startScanning()
                    }) {
                        Text("Znovu vyhledat")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12))
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                    .padding(.top, 4)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.08))
                .cornerRadius(16)
                .padding(.horizontal, 24)
            }
        }
        .preferredColorScheme(.dark)
    }
}
