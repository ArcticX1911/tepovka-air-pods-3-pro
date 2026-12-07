import SwiftUI
import HealthKit

@MainActor
class HeartRateManager: ObservableObject {
    private let healthStore = HKHealthStore()
    private var anchor: HKQueryAnchor?
    private var activeQuery: HKAnchoredObjectQuery?
    
    @Published var currentBPM: Int?
    @Published var lastUpdated: Date?
    @Published var sourceName: String = "Čekám na data..."
    @Published var statusMessage: String = "Inicializace..."
    
    private let heartRateType = HKQuantityType.quantityType(forIdentifier: .heartRate)!
    private let heartRateUnit = HKUnit.count().unitDivided(by: .minute())
    
    func requestAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else {
            statusMessage = "HealthKit není na tomto zařízení dostupný."
            return
        }
        
        let typesToRead: Set<HKObjectType> = [heartRateType]
        
        healthStore.requestAuthorization(toShare: nil, read: typesToRead) { [weak self] success, error in
            Task { @MainActor in
                if success {
                    self?.statusMessage = "Připojeno – nasaď si AirPods Pro 3"
                    self?.startLiveHeartRateQuery()
                } else {
                    self?.statusMessage = "Přístup zamítnut: \(error?.localizedDescription ?? "neznámá chyba")"
                }
            }
        }
    }
    
    func startLiveHeartRateQuery() {
        if let existingQuery = activeQuery {
            healthStore.stop(existingQuery)
        }
        
        let fiveMinutesAgo = Date().addingTimeInterval(-300)
        let predicate = HKQuery.predicateForSamples(withStart: fiveMinutesAgo, end: nil, options: .strictStartDate)
        
        let query = HKAnchoredObjectQuery(
            type: heartRateType,
            predicate: predicate,
            anchor: anchor,
            limit: HKObjectQueryNoLimit
        ) { [weak self] _, samples, _, newAnchor, _ in
            Task { @MainActor in
                self?.anchor = newAnchor
                self?.processSamples(samples)
            }
        }
        
        query.updateHandler = { [weak self] _, samples, _, newAnchor, _ in
            Task { @MainActor in
                self?.anchor = newAnchor
                self?.processSamples(samples)
            }
        }
        
        activeQuery = query
        healthStore.execute(query)
    }
    
    private func processSamples(_ samples: [HKSample]?) {
        guard let quantitySamples = samples as? [HKQuantitySample],
              let latestSample = quantitySamples.last else {
            return
        }
        
        let bpm = Int(latestSample.quantity.doubleValue(for: heartRateUnit).rounded())
        self.currentBPM = bpm
        self.lastUpdated = latestSample.endDate
        self.sourceName = latestSample.sourceRevision.source.name
        self.statusMessage = "Aktivní přenos"
    }
    
    func stopQuery() {
        if let existingQuery = activeQuery {
            healthStore.stop(existingQuery)
            activeQuery = nil
        }
    }
}

struct ContentView: View {
    @StateObject private var hrManager = HeartRateManager()
    
    var body: some View {
        VStack(spacing: 30) {
            Text("AirPods Pro 3 Tep")
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
            
            ZStack {
                Circle()
                    .fill(Color.red.opacity(0.12))
                    .frame(width: 220, height: 220)
                
                VStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.red)
                    
                    if let bpm = hrManager.currentBPM {
                        Text("\(bpm)")
                            .font(.system(size: 72, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text("BPM")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    } else {
                        Text("--")
                            .font(.system(size: 72, weight: .bold, design: .rounded))
                        Text("BPM")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            VStack(spacing: 8) {
                Text(hrManager.statusMessage)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                Text("Zdroj: \(hrManager.sourceName)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                if let date = hrManager.lastUpdated {
                    Text("Aktualizováno: \(date.formatted(date: .omitted, time: .standard))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
        .padding()
        .onAppear {
            hrManager.requestAuthorization()
        }
        .onDisappear {
            hrManager.stopQuery()
        }
    }
}
