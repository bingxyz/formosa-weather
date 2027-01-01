import SwiftUI

struct RegionPicker: View {
    @ObservedObject var locationRequest: CurrentLocationRequest
    let onLocate: (WeatherRegion, GeoPoint) -> Void
    let onSelect: (WeatherRegion) -> Void
    let onCancel: () -> Void
    private let currentRegionID: String
    @State private var countyID: String
    @State private var districtID: String
    @State private var isHoveringLocation = false
    @State private var isHoveringSubmit = false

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
        self.currentRegionID = region.id
        _countyID = State(initialValue: region.dataset)
        _districtID = State(initialValue: region.id)
    }

    var body: some View {
        let counties = RegionCatalog.counties
        let county = counties.first { $0.id == countyID }
        let districts = county?.districts ?? []
        let canSubmit = districtID != currentRegionID && districts.contains(where: { $0.id == districtID })

        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                Text("切換地區")
                    .font(.headline)
                HStack {
                    Button {
                        locationRequest.cancel()
                        onCancel()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.semibold))
                            Text("返回")
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回天氣")
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 6) {
                Button {
                    locationRequest.request(onSuccess: onLocate)
                } label: {
                    HStack(spacing: 8) {
                        if locationRequest.isLocating {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("正在定位")
                        } else {
                            Image(systemName: "location.fill")
                                .foregroundStyle(.tint)
                        }
                        Text(locationRequest.isLocating ? "正在定位…" : "使用目前位置")
                            .fontWeight(.medium)
                        Spacer()
                        if !locationRequest.isLocating {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        Color.primary.opacity(isHoveringLocation && !locationRequest.isLocating ? 0.10 : 0.06),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(locationRequest.isLocating)
                .onHover { isHoveringLocation = $0 }

                if let message = locationRequest.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }

            Divider()

            if counties.isEmpty {
                Text("無法讀取本機地區清單。")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 10) {
                        HStack {
                            Text("縣市")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("縣市", selection: $countyID) {
                                ForEach(counties) { Text($0.name).tag($0.id) }
                            }
                            .labelsHidden()
                            .fixedSize()
                            .onChange(of: countyID) { newCounty in
                                districtID = counties.first(where: { $0.id == newCounty })?.districts.first?.id ?? ""
                            }
                        }
                        HStack {
                            Text("鄉鎮市區")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("鄉鎮市區", selection: $districtID) {
                                ForEach(districts) { Text($0.name).tag($0.id) }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    .controlSize(.regular)

                    Button {
                        guard let county, let district = districts.first(where: { $0.id == districtID }) else { return }
                        locationRequest.cancel()
                        onSelect(county.region(for: district))
                    } label: {
                        Text("切換地區")
                            .fontWeight(.medium)
                            .foregroundStyle(canSubmit ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                canSubmit
                                    ? AnyShapeStyle(Color.accentColor.opacity(isHoveringSubmit ? 0.9 : 1.0))
                                    : AnyShapeStyle(Color.primary.opacity(0.06)),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
                    .onHover { isHoveringSubmit = $0 }
                }
            }

            Link("界線圖資：內政部國土測繪中心", destination: URL(string: "https://data.gov.tw/dataset/7441")!)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .pickerStyle(.menu)
    }
}
