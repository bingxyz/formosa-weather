import SwiftUI

struct RequestStatisticsView: View {
    @ObservedObject var statistics: RequestStatistics
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            summaryCards
            cacheAndTrafficCard
            datasetBreakdownSection
            recentRecordsSection
            footerNote
        }
        .padding(18)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 520, idealHeight: 620)
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("請求總覽")
                    .font(.headline)
                Text("本次啟動 · \(startedAtText(statistics.startedAt)) 起")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Button {
                statistics.reset()
            } label: {
                Label("重設統計", systemImage: "arrow.counterclockwise")
            }
            .disabled(statistics.networkRequestCount == 0 && statistics.cacheHitCount == 0)
        }
    }

    private var summaryCards: some View {
        HStack(spacing: 10) {
            metricCard(title: "API 請求", value: "\(statistics.networkRequestCount)", color: .primary)
            metricCard(title: "成功", value: "\(statistics.successCount)", color: successColor)
            metricCard(title: "快取命中", value: "\(statistics.cacheHitCount)", color: accentBlue)
            metricCard(title: "失敗", value: "\(statistics.failureCount)", color: failureColor)
        }
    }

    private func metricCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(cardBorder)
    }

    private var cacheAndTrafficCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("快取命中率")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(statistics.cacheHitRate.formatted(.percent.precision(.fractionLength(1))))
                    .font(.callout.weight(.semibold).monospacedDigit())
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    Capsule()
                        .fill(accentBlue)
                        .frame(width: max(0, proxy.size.width * CGFloat(statistics.cacheHitRate)))
                }
            }
            .frame(height: 5)
            HStack {
                Text("API 傳輸量")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(RequestStatistics.formatBytes(statistics.totalBytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(cardBorder)
    }

    private var datasetBreakdownSection: some View {
        let maxCount = max(1, RequestEvent.Category.allCases.map { statistics.categoryCounts[$0, default: 0] }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("各資料集請求次數")
                .font(.subheadline.weight(.semibold))
            VStack(spacing: 10) {
                ForEach(RequestEvent.Category.allCases) { category in
                    let count = statistics.categoryCounts[category, default: 0]
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(category.title)
                                .font(.callout)
                            Text(category.subtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 130, alignment: .leading)

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08))
                                if count > 0 {
                                    Capsule()
                                        .fill(accentBlue)
                                        .frame(width: max(6, proxy.size.width * CGFloat(count) / CGFloat(maxCount)))
                                }
                            }
                            .frame(height: 5)
                            .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 16)

                        Text("\(count)")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(count > 0 ? .primary : .secondary)
                            .frame(width: 32, alignment: .trailing)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(cardBorder)
        }
    }

    private var recentRecordsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("最近請求紀錄")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("最新 \(RequestStatistics.maxRecentRecords) 筆")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("時間").frame(width: 64, alignment: .leading)
                    Text("資料集").frame(maxWidth: .infinity, alignment: .leading)
                    Text("狀態").frame(width: 62, alignment: .center)
                    Text("耗時").frame(width: 58, alignment: .trailing)
                    Text("大小").frame(width: 64, alignment: .trailing)
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)

                Divider()

                if statistics.recentRecords.isEmpty {
                    Text("尚無請求紀錄")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 110)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(statistics.recentRecords) { record in
                                HStack(spacing: 8) {
                                    Text(recordTimeText(record.timestamp))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 64, alignment: .leading)
                                    Text(record.category.recordDisplayName)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .help(record.datasetCode)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    outcomeBadge(record.outcome)
                                        .frame(width: 62, alignment: .center)
                                    Text(RequestStatistics.formatDuration(record.durationMs))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 58, alignment: .trailing)
                                    Text(record.bytes.map(RequestStatistics.formatBytes) ?? "—")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 64, alignment: .trailing)
                                }
                                .font(.caption.monospacedDigit())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                if record.id != statistics.recentRecords.last?.id {
                                    Divider().opacity(0.5)
                                }
                            }
                        }
                    }
                    .frame(minHeight: 110, maxHeight: .infinity)
                }
            }
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(cardBorder)
        }
    }

    private func outcomeBadge(_ outcome: RequestEvent.Outcome) -> some View {
        let color: Color = switch outcome {
        case .success: successColor
        case .cacheHit: accentBlue
        case .httpError, .timeout, .offline, .failed: failureColor
        }
        return Text(outcome.badgeText)
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(color.opacity(colorScheme == .dark ? 0.20 : 0.14), in: Capsule())
    }

    private var footerNote: some View {
        HStack(spacing: 5) {
            Image(systemName: "info.circle")
            Text("統計僅代表本機應用程式的請求紀錄，非中央氣象署官方 API 額度。不記錄金鑰及定位資訊。")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var cardBackground: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.primary.opacity(0.04)
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 0.5)
    }

    private var successColor: Color {
        colorScheme == .dark ? Color(red: 0.30, green: 0.84, blue: 0.48) : Color(red: 0.10, green: 0.58, blue: 0.24)
    }

    private var accentBlue: Color {
        colorScheme == .dark ? Color(red: 0.28, green: 0.62, blue: 1.0) : Color(red: 0.06, green: 0.42, blue: 0.86)
    }

    private var failureColor: Color {
        colorScheme == .dark ? Color(red: 1.0, green: 0.42, blue: 0.40) : Color(red: 0.82, green: 0.18, blue: 0.18)
    }

    private func startedAtText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: date)
    }

    private func recordTimeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
