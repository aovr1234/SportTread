import SwiftUI

/// The cardio builder, opened from the Treadmill tab: pick a heart-rate range and a length; the app builds a warm-up,
/// a main part that it keeps moving to hold the range, and a cool-down.
struct CardioBuilderView: View {
    @EnvironmentObject private var runner: WorkoutRunner
    @EnvironmentObject private var treadmill: TreadmillController
    @EnvironmentObject private var heart: HeartRateMonitor
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cardioZone") private var zone = 3
    @AppStorage("cardioMinutes") private var minutes = 30
    @AppStorage("cardioControl") private var controlName = HeartRateHold.Control.smart.rawValue
    @AppStorage("cardioPush") private var push = true
    @AppStorage("cardioAllowJog") private var allowJog = false
    @AppStorage("cardioCustom") private var custom = false
    @AppStorage("cardioLow") private var customLow = 125
    @AppStorage("cardioHigh") private var customHigh = 140
    @State private var countdown: Int?
    @State private var task: Task<Void, Never>?

    private var profile: BodyProfile { BodyProfile.stored }
    private var control: HeartRateHold.Control { HeartRateHold.Control(rawValue: controlName) ?? .smart }

    private var target: CardioPlan.Target? {
        if custom || profile.zones == nil { return CardioPlan.Target(low: customLow, high: max(customHigh, customLow + 4)) }
        return profile.zones.map { CardioPlan.target(zone: zone, zones: $0) }
    }

    private var ready: Bool { heart.signal && treadmill.isReady && !runner.isActive && target != nil }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Pick a heart-rate range and a length. The app warms you up, then moves the speed and incline in small steps to keep your heart in the range, and cools you down. The tiles, STOP and the console always win.")
                        .font(.subheadline)
                }
                .listRowBackground(glassRow)

                Section("Range") {
                    if profile.zones != nil {
                        Picker("Range", selection: Binding(get: { custom ? 0 : zone }, set: { value in
                            if value == 0 { custom = true } else { custom = false; zone = value }
                        })) {
                            ForEach(1...5, id: \.self) { Text("Zone \($0)").tag($0) }
                            Text("Custom").tag(0)
                        }
                        .pickerStyle(.segmented)
                    } else {
                        Text("Add your age in Setup › About you to use zones, or set a range by hand.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    if custom || profile.zones == nil {
                        Stepper("From \(customLow) bpm", value: $customLow, in: 90...190, step: 5)
                        Stepper("To \(max(customHigh, customLow + 4)) bpm", value: $customHigh, in: 95...195, step: 5)
                    }
                    if let target {
                        Text("Keeps your heart at \(target.text)")
                            .font(.headline)
                            .foregroundStyle(Theme.lime)
                    }
                }
                .listRowBackground(glassRow)

                Section("Length") {
                    Stepper("\(minutes) minutes", value: $minutes, in: CardioPlan.minMinutes...90, step: 5)
                    Text("Includes a 5-minute warm-up and a 4-minute cool-down.").font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(glassRow)

                Section {
                    Picker("Moves", selection: $controlName) {
                        ForEach(HeartRateHold.Control.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Push me", isOn: $push)
                    Toggle("Allow jogging speeds", isOn: $allowJog)
                } header: {
                    Text("How it works")
                } footer: {
                    Text("Smart climbs the incline first (to 6%), then adds speed, and comes back down the same way. If you slow down by hand, it adds incline to keep the effort. Push me starts in the lower part of the range and rises toward the top as the workout goes. Without jogging speeds it stays at your walking speeds and uses the incline instead. It leaves the warm-up and cool-down alone and cools you down early if your heart rate reaches 92% of your maximum.")
                }
                .listRowBackground(glassRow)

                Section {
                    check("Heart-rate sensor connected and sending", heart.signal)
                    check("Treadmill connected", treadmill.isReady)
                    Label("Clip on the safety key and stay near the console.", systemImage: "key.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        if countdown != nil { cancel() } else { begin() }
                    } label: {
                        Label(countdown.map { "\($0)… tap to cancel" } ?? "Start cardio", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!ready && countdown == nil)
                }
                .listRowBackground(glassRow)
            }
            .sportList()
            .navigationTitle("Cardio builder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { cancel(); dismiss() } } }
        }
    }

    private func check(_ text: String, _ ok: Bool) -> some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "circle")
            .font(.subheadline)
            .foregroundStyle(ok ? Theme.lime : Color.secondary)
    }

    private func begin() {
        guard let target else { return }
        countdown = 3
        task = Task { @MainActor in
            for n in stride(from: 3, through: 1, by: -1) {
                countdown = n
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            countdown = nil
            task = nil
            runner.startCardio(minutes: minutes, target: target, control: control, push: push, allowJog: allowJog)
            dismiss()
        }
    }

    private func cancel() {
        task?.cancel()
        task = nil
        countdown = nil
    }
}
