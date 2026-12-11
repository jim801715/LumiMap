//
//  PhotoDetailView.swift
//  LumiMap
//
//  照片详情页（FR-06）：大图 + 拍摄时间 + 地点 + 设备信息
//  支持左右滑动切换同一聚合点内的上一张/下一张照片。
//

import SwiftUI

struct PhotoDetailView: View {
    let spots: [PhotoSpot]
    @State private var selection: Int

    init(spots: [PhotoSpot], initialIndex: Int) {
        self.spots = spots
        let clamped = min(max(initialIndex, 0), max(spots.count - 1, 0))
        _selection = State(initialValue: clamped)
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(Array(spots.enumerated()), id: \.element.id) { index, spot in
                PhotoDetailPage(spot: spot)
                    .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: spots.count > 1 ? .automatic : .never))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .navigationTitle(spots.indices.contains(selection)
                         ? "照片详情 \(selection + 1)/\(spots.count)"
                         : "照片详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    move(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(selection <= 0)
                .accessibilityLabel("上一张")

                Button {
                    move(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(selection >= spots.count - 1)
                .accessibilityLabel("下一张")
            }
        }
    }

    private func move(by delta: Int) {
        let target = selection + delta
        guard spots.indices.contains(target) else { return }
        withAnimation { selection = target }
    }
}

/// 单张照片详情页（TabView 中的一页）
private struct PhotoDetailPage: View {
    let spot: PhotoSpot

    @State private var fullImage: UIImage?
    @State private var detail: PhotoDetail?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let image = fullImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .cornerRadius(12)
                } else {
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                        .frame(height: 300)
                        .overlay(ProgressView())
                        .cornerRadius(12)
                }

                VStack(alignment: .leading, spacing: 12) {
                    infoRow(icon: "calendar", title: "拍摄时间", value: dateText)
                    infoRow(icon: "location", title: "拍摄地点", value: spot.displayCity)
                    infoRow(icon: "camera", title: "坐标", value: coordinateText)
                    if let model = detail?.location {
                        infoRow(icon: "map", title: "精确位置",
                                value: String(format: "%.5f, %.5f",
                                              model.coordinate.latitude,
                                              model.coordinate.longitude))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)
            }
            .padding()
        }
        .onAppear {
            let imgId = PhotoLibraryService.shared.requestFullImage(for: spot.id) { img in
                DispatchQueue.main.async { self.fullImage = img }
            }
            _ = imgId
            detail = PhotoLibraryService.shared.photoDetail(for: spot.id)
        }
    }

    private func infoRow(icon: String, title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.blue)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.body)
            }
            Spacer()
        }
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy 年 MM 月 dd 日 HH:mm"
        return formatter.string(from: spot.creationDate)
    }

    private var coordinateText: String {
        String(format: "%.5f, %.5f",
               spot.coordinateWGS84.latitude,
               spot.coordinateWGS84.longitude)
    }
}
