import SwiftUI
import VitalsCore

public struct StorageCardView: View {
    public let storage: StorageSnapshot
    public let showDiskIO: Bool
    @State private var showExtraVolumes = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(storage: StorageSnapshot, showDiskIO: Bool) {
        self.storage = storage
        self.showDiskIO = showDiskIO
    }

    public var body: some View {
        let vol = storage.primaryVolume

        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Storage")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                    Text(vol.name)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if showDiskIO, let read = storage.readBytesPerSec, let write = storage.writeBytesPerSec {
                    VStack(alignment: .trailing, spacing: 2) {
                        ioBadge(
                            rate: read,
                            label: "read",
                            color: VitalsTheme.metricBlue(colorScheme)
                        )
                        ioBadge(
                            rate: write,
                            label: "write",
                            color: VitalsTheme.metricCoral(colorScheme)
                        )
                    }
                } else {
                    Text("\(VitalsFormatters.wholePercent(vol.usedPercent)) used")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        .monospacedDigit()
                }
            }

            // Capacity bar (Used + subtle Purgeable segment, budgeted within width)
            capacityBar(for: vol)
                .frame(height: 8)

            // Footer
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                HStack(spacing: 4) {
                    Text(VitalsFormatters.storageUsedOfTotal(usedBytes: vol.usedBytes, totalBytes: vol.totalBytes))
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        .monospacedDigit()

                    if vol.purgeableBytes > 1_000_000_000 {
                        Text("· \(VitalsFormatters.storageBytes(vol.purgeableBytes)) purgeable")
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)

                Spacer(minLength: 4)

                Text("\(VitalsFormatters.storageBytes(vol.freeBytes)) free")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                    .monospacedDigit()
                    .lineLimit(1)
            }

            // Conditional extra mounted local volumes
            if !storage.extraVolumes.isEmpty {
                Divider()
                    .opacity(0.4)

                Button {
                    if reduceMotion {
                        showExtraVolumes.toggle()
                    } else {
                        withAnimation(.snappy(duration: 0.22)) {
                            showExtraVolumes.toggle()
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: showExtraVolumes ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                        let count = storage.extraVolumes.count
                        Text("+\(count) external \(count == 1 ? "volume" : "volumes")")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showExtraVolumes {
                    VStack(spacing: 6) {
                        ForEach(storage.extraVolumes) { extra in
                            HStack(spacing: 8) {
                                Text(extra.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                                    .lineLimit(1)
                                    .frame(maxWidth: 96, alignment: .leading)

                                GeometryReader { geo in
                                    let w = max(0, geo.size.width)
                                    let frac = CGFloat(min(100, max(0, extra.usedPercent)) / 100.0)
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(VitalsTheme.trackFill(colorScheme))
                                        if extra.usedBytes > 0 && w > 0 {
                                            Capsule()
                                                .fill(VitalsTheme.storageBarColor(extra.usedPercent, scheme: colorScheme))
                                                .frame(width: min(w, max(2, w * frac)))
                                        }
                                    }
                                }
                                .frame(height: 4)

                                Text("\(VitalsFormatters.storageBytes(extra.freeBytes)) free")
                                    .font(.system(size: 10.5, weight: .regular))
                                    .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .vitalsCard()
    }

    private func ioBadge(rate: Double, label: String, color: Color) -> some View {
        let isActive = rate >= 1_000
        return HStack(spacing: 4) {
            Circle()
                .fill(isActive ? color : VitalsTheme.tertiaryText(colorScheme))
                .frame(width: 5, height: 5)
            Text(VitalsFormatters.throughput(rate))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isActive ? VitalsTheme.primaryText(colorScheme) : VitalsTheme.tertiaryText(colorScheme))
                .monospacedDigit()
            Text(label)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                .frame(width: 28, alignment: .leading)
        }
    }

    private func capacityBar(for vol: VolumeSnapshot) -> some View {
        GeometryReader { geo in
            let totalWidth = max(0, geo.size.width)
            let usedFrac = CGFloat(min(100, max(0, vol.usedPercent)) / 100.0)
            let purgeFrac = CGFloat(min(100 - min(100, max(0, vol.usedPercent)), max(0, vol.purgeablePercent)) / 100.0)

            let showPurge = (totalWidth * purgeFrac) > 2.0 && vol.purgeableBytes > 0
            let gap: CGFloat = (showPurge && vol.usedBytes > 0) ? 1.5 : 0
            let usable = max(0, totalWidth - gap)
            let rawUsedW = vol.usedBytes > 0 ? max(4, usable * usedFrac) : 0
            let usedW = min(usable, rawUsedW)
            let purgeW = showPurge ? min(max(0, usable - usedW), usable * purgeFrac) : 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(VitalsTheme.trackFill(colorScheme))

                HStack(spacing: gap) {
                    if usedW > 0 {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(VitalsTheme.storageBarColor(vol.usedPercent, scheme: colorScheme))
                            .frame(width: usedW)
                    }

                    if purgeW > 0 {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.24 : 0.18))
                            .frame(width: purgeW)
                    }
                }
            }
            .clipShape(Capsule())
        }
    }
}
