//
//  PhotoThumbnailView.swift
//  LumiMap
//
//  可复用的照片缩略图组件
//

import SwiftUI
import Photos

struct PhotoThumbnailView: View {
    let spot: PhotoSpot
    let size: CGFloat

    @State private var image: UIImage?
    @State private var requestId: PHImageRequestID = 0

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.2))
                    .overlay(ProgressView())
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .cornerRadius(8)
        .onAppear {
            let id = PhotoLibraryService.shared.requestThumbnail(for: spot.id) { img in
                DispatchQueue.main.async { self.image = img }
            }
            requestId = id
        }
        .onDisappear {
            if requestId > 0 {
                PHImageManager.default().cancelImageRequest(requestId)
            }
        }
    }
}
