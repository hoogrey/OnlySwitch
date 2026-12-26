#if os(macOS)
import ComposableArchitecture
import Foundation

public enum TailscaleProbeResult: Equatable, Sendable { case connected(TailscaleProbe), noConnection, failed(TailscaleError) }

@Reducer
public struct TailscaleFeature {
    public enum Tab: Hashable, Sendable { case devices, accounts, network }

    @ObservableState
    public struct State: Equatable {
        public var tab: Tab = .devices
        var isPolling = false
        var probeGeneration = 0
        var histories: [String: TailscaleProbeHistory] = [:]
        var copiedAddress: String?
        var copiedDiagnosticsID: String?
        var displayedStatus: TailscaleConnection.Status {
            snapshotFailed ? .unavailable : snapshot?.connection.status ?? .unavailable
        }
        var localAddress: String? {
            guard displayedStatus == .running else { return nil }
            return TailscaleConnection.validatedIPAddress(snapshot?.connection.primaryIPAddress)
        }
        var snapshotFailed = false
        var activeAccountID: String? { snapshot?.accounts.first(where: \.isActive)?.id }
        func deviceAddress(_ id: String) -> String? {
            guard snapshot?.devicesAvailable == true, snapshot?.connection.status == .running,
                  activeAccountID != nil else { return nil }
            return TailscaleConnection.validatedIPAddress(snapshot?.devices.first(where: { $0.id == id })?.ipAddress)
        }

        mutating func clearMeasurements() {
            probingDeviceID = nil
            histories.removeAll()
            probeResults.removeAll()
            copiedAddress = nil
            copiedDiagnosticsID = nil
        }

        // Results belong to the active account and the measured address, even
        // when the same stable ID is returned by another account or network.
        mutating func reconcileMeasurements(with next: TailscaleSnapshot) {
            guard let account = activeAccountID, next.accounts.first(where: \.isActive)?.id == account,
                  next.connection.status == .running, next.devicesAvailable else {
                clearMeasurements()
                return
            }
            guard probingDeviceID != nil || !probeResults.isEmpty else { return }
            var previous: [String: String] = [:]
            for device in snapshot?.devices ?? [] { previous[device.id] = device.ipAddress }
            let retained = Set(next.devices.compactMap { device -> String? in
                guard let address = device.ipAddress, previous[device.id] == address else { return nil }
                return device.id
            })
            if let id = probingDeviceID, !retained.contains(id) { probingDeviceID = nil }
            if let id = copiedDiagnosticsID, !retained.contains(id) { copiedDiagnosticsID = nil }
            histories = histories.filter { retained.contains($0.key) }
            probeResults = probeResults.filter { retained.contains($0.key) }
        }

        public var snapshot: TailscaleSnapshot?
        public var pinnedDeviceIDs: Set<String> = []
        public var probingDeviceID: String?
        public var probeResults: [String: TailscaleProbeResult] = [:]
        public var selectedAccountID: String?
        public var error: TailscaleError?
        public var isLoading = false
        public var mutation: TailscaleOperation?
        public var generation = 0
        public var logoutConfirmation = false
        public var logoutAccountID: String?
        public var isCancellingAuthorization = false
        public init() {}
        public var sortedDevices: [TailscaleDevice] {
            (snapshot?.devices ?? []).sorted { left, right in
                let a = pinnedDeviceIDs.contains(left.id), b = pinnedDeviceIDs.contains(right.id)
                guard a == b else { return a }
                if (left.online == true) != (right.online == true) { return left.online == true }
                let comparison = left.name.localizedStandardCompare(right.name)
                return comparison == .orderedSame ? left.id < right.id : comparison == .orderedAscending
            }
        }
        public var isBusy: Bool { isLoading || mutation != nil || isCancellingAuthorization }
        public var selectedAccount: TailscaleAccount? { snapshot?.accounts.first { $0.id == selectedAccountID } }
        public var canManageSelectedAccount: Bool { selectedAccount?.isActive == true && !isBusy }
    }

    public enum Action: Sendable {
        case appeared, disappeared, refresh, monitorDevices, pollDevices
        case tabChanged(Tab), stopProbe, copyLocalAddress, copied(String), clearCopy
        case diagnosticsCopied(String, String)
        case togglePin(String), copyDeviceAddress(String), probeDevice(String), restartProbe(String), copyDiagnostics(String)
        case probeResponse(Int, String, String, Result<TailscaleProbe?, TailscaleError>)
        case selectAccount(String), connectChanged(Bool), addAccount, switchAccount
        case logout, confirmLogout, dismissLogout, renew, cancelLogin
        case preferenceChanged(TailscalePreference, Bool)
        case openApplication, openDownload, externalFailure(TailscaleError)
        case snapshotResponse(Int, Result<TailscaleSnapshot, TailscaleError>)
        case operationCompleted(Int), operationFailed(Int, TailscaleError)
        case authorizationCancelled(Int)
    }
    // TCA cancellation keys are shared across root stores. Each visible host
    // must be able to stop its own work without cancelling another window.
    private struct CancellationIDs {
        let refresh = UUID()
        let mutation = UUID()
        let authorizationCancellation = UUID()
        let probe = UUID()
        let monitor = UUID()
        let copy = UUID()
    }
    private let cancellation = CancellationIDs()
    @Dependency(\.tailscaleClient) private var client
    @Dependency(\.continuousClock) private var clock
    @Dependency(\.date.now) private var now
    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .togglePin(let id):
                guard !state.isBusy, state.snapshot?.devicesAvailable == true, state.snapshot?.connection.status == .running,
                      let account = state.snapshot?.accounts.first(where: \.isActive)?.id,
                      state.snapshot?.devices.contains(where: { $0.id == id }) == true else { return .none }
                if state.pinnedDeviceIDs.contains(id) { state.pinnedDeviceIDs.remove(id) }
                else { state.pinnedDeviceIDs.insert(id) }
                client.savePins(account, state.pinnedDeviceIDs)
                return .none
            case .monitorDevices:
                return .run { [clock] send in
                    while !Task.isCancelled {
                        try await clock.sleep(for: .seconds(10))
                        await send(.pollDevices)
                    }
                }.cancellable(id: cancellation.monitor, cancelInFlight: true)
            case .pollDevices:
                guard state.tab == .devices, !state.isBusy, !state.isPolling,
                      !state.logoutConfirmation, state.snapshot != nil else { return .none }
                return refresh(&state, silently: true)
            case .tabChanged(let tab):
                guard tab != state.tab else { return .none }
                state.tab = tab
                if tab == .devices {
                    guard !state.isBusy, !state.isPolling else { return .none }
                    return refresh(&state, silently: true)
                }
                state.probingDeviceID = nil
                return .cancel(id: cancellation.probe)
            case .copyDeviceAddress(let id):
                guard !state.isBusy, let address = state.deviceAddress(id) else { return .none }
                return copy(address)
            case .copyLocalAddress:
                guard !state.isBusy, let address = state.localAddress else { return .none }
                return copy(address)
            case .copied(let address):
                state.copiedDiagnosticsID = nil
                state.copiedAddress = address
                return .none
            case .diagnosticsCopied(let account, let id):
                guard state.activeAccountID == account, state.histories[id] != nil else { return .none }
                state.copiedAddress = nil
                state.copiedDiagnosticsID = id
                return .none
            case .clearCopy:
                state.copiedAddress = nil
                state.copiedDiagnosticsID = nil
                return .none
            case .copyDiagnostics(let id):
                guard !state.isBusy, let account = state.activeAccountID, let history = state.histories[id], state.deviceAddress(id) != nil else { return .none }
                let report = TailscaleDiagnostics.report(history, result: state.probeResults[id], online: state.snapshot?.devices.first(where: { $0.id == id })?.online)
                return copy(report, diagnostics: (account, id))
            case .restartProbe(let id):
                guard state.probingDeviceID == id else { return .none }
                state.probingDeviceID = nil
                return .concatenate(.cancel(id: cancellation.probe), .send(.probeDevice(id)))
            case .probeDevice(let id):
                guard state.tab == .devices, !state.isBusy, state.probingDeviceID == nil,
                      let address = state.deviceAddress(id), let account = state.activeAccountID else { return .none }
                state.probingDeviceID = id
                state.probeResults[id] = nil
                state.histories[id] = nil
                state.probeGeneration += 1
                return probe(state.probeGeneration, account: account, id: id, address: address)
            case .stopProbe:
                state.probingDeviceID = nil
                return .cancel(id: cancellation.probe)
            case .probeResponse(let ticket, let account, let id, let result):
                guard ticket == state.probeGeneration, state.probingDeviceID == id,
                      state.activeAccountID == account else { return .none }
                switch result {
                case .success(let value):
                    let date = now
                    state.probeResults[id] = value.map(TailscaleProbeResult.connected) ?? .noConnection
                    state.histories[id, default: .init(updatedAt: date)].record(value, at: date)
                case .failure(let error):
                    state.probingDeviceID = nil
                    if state.histories[id] == nil { state.histories[id] = .init(updatedAt: now) }
                    state.probeResults[id] = .failed(error)
                    if !state.isBusy, !state.isPolling { return refresh(&state, silently: true) }
                }
                return .none
            case .appeared:
                guard state.mutation == nil, !state.isCancellingAuthorization else { return .none }
                return refresh(&state)
            case .refresh:
                guard state.mutation == nil, !state.isCancellingAuthorization else { return .none }
                state.error = nil
                return refresh(&state)
            case .disappeared:
                state.clearMeasurements()
                state.isPolling = false
                state.isLoading = false; state.logoutConfirmation = false; state.logoutAccountID = nil
                state.isCancellingAuthorization = false
                let cancelLogin = state.mutation?.isAuthorization == true
                if cancelLogin { state.mutation = nil }
                if state.mutation == nil { state.generation += 1 }
                return .merge(
                    .cancel(id: cancellation.monitor), .cancel(id: cancellation.copy),
                    .cancel(id: cancellation.refresh), .cancel(id: cancellation.probe),
                    .cancel(id: cancellation.authorizationCancellation),
                    cancelLogin ? .cancel(id: cancellation.mutation) : .none
                )
            case .selectAccount(let id):
                guard !state.isBusy, !state.logoutConfirmation, state.snapshot?.accounts.contains(where: { $0.id == id }) == true else { return .none }
                state.selectedAccountID = id
                return .none
            case .connectChanged(let connected):
                guard state.snapshot != nil else { return .none }
                return perform(connected ? .connect : .disconnect, state: &state)
            case .addAccount: return perform(.login, state: &state)
            case .switchAccount:
                guard let account = state.selectedAccount, !account.isActive else { return .none }
                return perform(.switchAccount(account.id), state: &state)
            case .logout:
                guard state.canManageSelectedAccount else { return .none }
                state.logoutConfirmation = true
                state.logoutAccountID = state.selectedAccountID
                return .none
            case .dismissLogout:
                state.logoutConfirmation = false; state.logoutAccountID = nil
                return .none
            case .confirmLogout:
                guard state.logoutConfirmation, state.canManageSelectedAccount,
                      let id = state.logoutAccountID, id == state.selectedAccountID else { return .none }
                state.logoutConfirmation = false; state.logoutAccountID = nil
                return perform(.forAccount(id, .logout), state: &state)
            case .renew:
                guard state.canManageSelectedAccount else { return .none }
                return perform(.renew, state: &state)
            case .preferenceChanged(let preference, let enabled):
                guard let snapshot = state.snapshot, snapshot.preferencesAvailable,
                      snapshot.preferences[preference] != nil, !snapshot.connection.requiresAuthentication else { return .none }
                return perform(.setPreference(preference, enabled), state: &state)
            case .cancelLogin:
                guard state.mutation?.isAuthorization == true else { return .none }
                state.generation += 1; state.mutation = nil; state.isCancellingAuthorization = true
                let ticket = state.generation
                // Cancellation owns the actual child until it has exited. Only
                // then read back any account the browser might have authorized.
                return .concatenate(.cancel(id: cancellation.mutation), .run { [client] send in
                    await client.waitForIdle()
                    try Task.checkCancellation()
                    await send(.authorizationCancelled(ticket))
                }.cancellable(id: cancellation.authorizationCancellation))
            case .authorizationCancelled(let ticket):
                guard ticket == state.generation, state.isCancellingAuthorization else { return .none }
                state.isCancellingAuthorization = false
                return refresh(&state)
            case .snapshotResponse(let ticket, let result):
                guard ticket == state.generation, state.mutation == nil else { return .none }
                state.isLoading = false
                state.isPolling = false
                let wasProbing = state.probingDeviceID != nil
                switch result {
                case .success(let snapshot):
                    let activeAccount = snapshot.accounts.first(where: \.isActive)?.id
                    state.reconcileMeasurements(with: snapshot)
                    state.snapshot = snapshot
                    if state.snapshotFailed { state.error = nil }
                    state.snapshotFailed = false
                    state.pinnedDeviceIDs = activeAccount.map { client.loadPins($0) } ?? []
                    if state.logoutAccountID != nil, state.logoutAccountID != snapshot.accounts.first(where: \.isActive)?.id {
                        state.logoutConfirmation = false; state.logoutAccountID = nil
                    }
                    if !snapshot.accounts.contains(where: { $0.id == state.selectedAccountID }) {
                        state.selectedAccountID = snapshot.accounts.first(where: \.isActive)?.id ?? snapshot.accounts.first?.id
                    }
                case .failure(let error):
                    state.error = error
                    state.snapshotFailed = true
                    state.clearMeasurements()
                    state.snapshot?.devicesAvailable = false
                    state.snapshot?.devices = []
                }
                if wasProbing, state.probingDeviceID == nil { return .cancel(id: cancellation.probe) }
                return .none
            case .operationCompleted(let ticket):
                guard ticket == state.generation else { return .none }
                state.mutation = nil
                return refresh(&state)
            case .operationFailed(let ticket, let error):
                guard ticket == state.generation else { return .none }
                state.mutation = nil; state.error = error
                return refresh(&state)
            case .externalFailure(let error):
                state.error = error
                return .none
            case .openApplication:
                return .run { [client] _ in await client.openApplication() }
            case .openDownload:
                return .run { [client] _ in await client.openDownload() }
            }
        }
    }

    private func copy(_ value: String, diagnostics: (String, String)? = nil) -> Effect<Action> {
        .run { [client, clock] send in
            guard await client.copyAddress(value), !Task.isCancelled else { return }
            if let (account, id) = diagnostics { await send(.diagnosticsCopied(account, id)) }
            else { await send(.copied(value)) }
            try await clock.sleep(for: .milliseconds(1_500))
            await send(.clearCopy)
        }.cancellable(id: cancellation.copy, cancelInFlight: true)
    }

    private func probe(_ ticket: Int, account: String, id: String, address: String) -> Effect<Action> {
        .run { [client, clock] send in
            while !Task.isCancelled {
                // Start the interval with the sample. Slow calls never overlap,
                // and a delayed reply does not cause a burst of catch-up pings.
                async let interval: Void = clock.sleep(for: .seconds(1))
                do {
                    let sample = try await client.probe(account, id, address)
                    try Task.checkCancellation()
                    await send(.probeResponse(ticket, account, id, .success(sample)))
                } catch is CancellationError { return }
                catch {
                    await send(.probeResponse(ticket, account, id, .failure(.sanitized(error))))
                    return
                }
                try await interval
            }
        }.cancellable(id: cancellation.probe, cancelInFlight: true)
    }

    private func refresh(_ state: inout State, silently: Bool = false) -> Effect<Action> {
        state.generation += 1
        state.isLoading = !silently
        state.isPolling = silently
        let ticket = state.generation
        return .run { [client] send in
            do {
                // A just-dismissed authorization may still be reaping its child.
                await client.waitForIdle()
                try Task.checkCancellation()
                await send(.snapshotResponse(ticket, .success(try await client.settingsSnapshot())))
            }
            catch is CancellationError { }
            catch { await send(.snapshotResponse(ticket, .failure(.sanitized(error)))) }
        }.cancellable(id: cancellation.refresh, cancelInFlight: true)
    }
    private func perform(_ operation: TailscaleOperation, state: inout State) -> Effect<Action> {
        guard !state.isBusy, !state.logoutConfirmation else { return .none }
        let scopedOperation: TailscaleOperation
        let intent: TailscaleAccountOperation? = switch operation {
        case .connect: .connect
        case .disconnect: .disconnect
        case .logout: .logout
        case .renew: .renew
        case .setPreference(let preference, let enabled): .setPreference(preference, enabled)
        default: nil
        }
        if let intent {
            guard let id = state.snapshot?.accounts.first(where: \.isActive)?.id else {
                state.error = .authenticationRequired
                return .none
            }
            scopedOperation = .forAccount(id, intent)
        } else { scopedOperation = operation }
        state.generation += 1; state.mutation = scopedOperation; state.error = nil
        let ticket = state.generation
        state.clearMeasurements()
        state.isPolling = false
        return .merge(.cancel(id: cancellation.refresh), .cancel(id: cancellation.copy), .cancel(id: cancellation.probe), .run { [client] send in
            do {
                try await client.perform(scopedOperation)
                try Task.checkCancellation()
                await send(.operationCompleted(ticket))
            } catch is CancellationError { }
            catch { await send(.operationFailed(ticket, .sanitized(error))) }
        }.cancellable(id: cancellation.mutation))
    }
}
#endif
