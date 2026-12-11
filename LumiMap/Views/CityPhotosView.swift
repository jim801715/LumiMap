//
//  CityPhotosView.swift
//  LumiMap
//
//  城市聚合点开后的照片墙（对应 FR-02 点开看照片、FR-06 照片详情）
//

import SwiftUI

struct CityPhotosView: View {
    let cluster: CityCluster
    let onDismiss: () -> Void

    private let columns = [GridItem(.flexible(), spacing: 8),
                           GridItem(.flexible(), spacing: 8),
                           GridItem(.flexible(), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(Array(cluster.sortedSpots.enumerated()), id: \.element.id) { index, spot in
                            NavigationLink {
                                PhotoDetailView(spots: cluster.sortedSpots, initialIndex: index)
                            } label: {
                                PhotoThumbnailView(spot: spot, size: 110)
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.top)
            }
            .navigationTitle(cluster.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { onDismiss() }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(cluster.name)
                .font(.title2.bold())
            Text("共 \(cluster.count) 张照片 · \(dateRangeText)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }

    private var dateRangeText: String {
        guard let first = cluster.sortedSpots.first,
              let last = cluster.sortedSpots.last else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"
        return "\(formatter.string(from: first.creationDate)) - \(formatter.string(from: last.creationDate))"
    }
}
