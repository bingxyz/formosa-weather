import SwiftUI

struct RegionPicker: View {
    @ObservedObject var locationRequest: CurrentLocationRequest
    let onLocate: (WeatherRegion, GeoPoint) -> Void
    let onSelect: (WeatherRegion) -> Void
    let onCancel: () -> Void
    @State private var countyID: String
    @State private var districtID: String

    init(
        region: WeatherRegion,
        locationRequest: CurrentLocationRequest,
        onLocate: @escaping (WeatherRegion, GeoPoint) -> Void,
        onSelect: @escaping (WeatherRegion) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.locationRequest = locationRequest
        self.onLocate = onLocate
        self.onSelect = onSelect
        self.onCancel = onCancel
        _countyID = State(initialValue: region.dataset)
        _districtID = State(initialValue: region.id)
    }

    var body: some View {
        let counties = RegionCatalog.counties
        let county = counties.first { $0.id == countyID }
        let districts = county?.districts ?? []

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    locationRequest.cancel()
                    onCancel()
                } label: {
                    Label("返回天氣", systemImage: "chevron.left")
                }
                Spacer()
                Text("切換地區").font(.headline)
            }
            HStack {
                Button {
                    locationRequest.request(onSuccess: onLocate)
                } label: {
                    Label("使用目前位置", systemImage: "location")
                }
                .disabled(locationRequest.isLocating)
                if locationRequest.isLocating {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("正在定位")
                }
            }
            if let message = locationRequest.message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Divider()
            if counties.isEmpty {
                Text("無法讀取本機地區清單。")
                    .foregroundStyle(.secondary)
            } else {
                Picker("縣市", selection: $countyID) {
                    ForEach(counties) { Text($0.name).tag($0.id) }
                }
                .onChange(of: countyID) { newCounty in
                    districtID = counties.first(where: { $0.id == newCounty })?.districts.first?.id ?? ""
                }
                Picker("鄉鎮市區", selection: $districtID) {
                    ForEach(districts) { Text($0.name).tag($0.id) }
                }
                Button("切換") {
                    guard let county, let district = districts.first(where: { $0.id == districtID }) else { return }
                    locationRequest.cancel()
                    onSelect(county.region(for: district))
                }
                .buttonStyle(.borderedProminent)
                .disabled(!districts.contains(where: { $0.id == districtID }))
            }
            Link("界線圖資：內政部國土測繪中心", destination: URL(string: "https://data.gov.tw/dataset/7441")!)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .pickerStyle(.menu)
    }
}
