//
//  PhotoDetailView.swift
//  LumiMap
//
//  照片详情页（FR-06）：大图 + 拍摄时间 + 地点 + 设备信息
//

import SwiftUI

struct PhotoDetailView: View {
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
        .navigationTitle("照片详情")
        .navigationBarTitleDisplayMode(.inline)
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
