import AVFoundation
import Photos
import SwiftUI
import UIKit

/// 불러올 곳 후보 — 사진첩의 앨범 하나, 또는 앨범을 묶은 폴더 하나
struct SourceInfo: Identifiable {
    let id: String
    let title: String
    let isFolder: Bool
    /// 대략의 장수. 사진첩이 바로 알려주지 않으면 nil.
    let photoCount: Int?
}

private final class Box<V>: @unchecked Sendable {
    var value: V
    init(_ value: V) { self.value = value }
}

/// 사진첩 읽기 전용 창구. 사진을 고치거나 지우지 않는다(앨범 만들기만 예외).
///
/// 행사 사진을 전부 모아 둔 앨범 하나를 고르면 그 안의 사진을 계속 따라간다.
/// 어느 행사 사진인지는 앨범이 아니라 앱의 기록(사진별 event)이 정한다.
@MainActor
final class PhotoLibrary: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published private(set) var status: PHAuthorizationStatus = .notDetermined
    @Published private(set) var sourceId: String?
    @Published private(set) var sourceTitle = ""
    /// 고른 앨범 안의 모든 사진
    @Published private(set) var all: [PHAsset] = []
    /// 로컬 ID → 기록 키
    @Published private(set) var keys: [String: String] = [:]
    /// 로컬 ID → 앨범에 넣은 순서. 촬영 시각이 아니라 **저장한 순서**로 이웃을 찾을 때 쓴다.
    /// 앨범을 정렬 없이 읽으면 넣은 순서대로 온다. 폴더면 앨범마다 매기고 앨범 사이를 크게 띄운다.
    private(set) var addedOrder: [String: Int] = [:]

    private(set) var byId: [String: PHAsset] = [:]
    private let store: CatalogStore
    private let images = PHCachingImageManager()
    private var observing = false
    /// 사진첩은 앱이 붙잡고 있는 조회 결과가 바뀔 때만 변경 알림을 보낸다.
    /// 읽고 바로 버리면 앨범에 사진을 넣어도 알림이 안 와서 화면이 그대로였다.
    private var watched: [AnyObject] = []
    private var loading = false
    private var again = false
    private let keysURL: URL

    init(store: CatalogStore) {
        self.store = store
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        keysURL = dir.appendingPathComponent("keys.json")
        super.init()
        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        sourceId = UserDefaults.standard.string(forKey: "fff.source")
        // 키 대응표를 저장해 둔다 — 없으면 켤 때마다 잠깐 모든 사진이 미분류로 보인다
        if let data = try? Data(contentsOf: keysURL), let saved = try? JSONDecoder().decode([String: String].self, from: data) {
            keys = saved
        }
        if status == .authorized {
            observe()
            reload()
        }
    }

    /// 전체 허용 + 앨범 선택까지 끝났는지. "선택한 사진만"으로는 앨범을 따라갈 수 없다.
    var isReady: Bool { status == .authorized && sourceId != nil }

    func requestAccess() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if status == .authorized {
            observe()
            reload()
        }
    }

    private func observe() {
        guard !observing else { return }
        observing = true
        PHPhotoLibrary.shared().register(self)
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in self.reload() }
    }

    // MARK: 불러올 곳

    nonisolated private static var imageOptions: PHFetchOptions {
        let o = PHFetchOptions()
        // 영상도 같이 — 행사에서 찍은 짧은 클립도 같은 기록(행사·사진사·사용 이력)으로 다룬다
        o.predicate = NSPredicate(format: "mediaType == %d || mediaType == %d",
                                  PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return o
    }

    /// 정렬 없이 — 앨범에 넣은 순서 그대로
    nonisolated private static var addedOptions: PHFetchOptions {
        let o = PHFetchOptions()
        o.predicate = imageOptions.predicate
        return o
    }

    nonisolated private static func order(_ album: PHAssetCollection, base: Int) -> [String: Int] {
        var map: [String: Int] = [:]
        PHAsset.fetchAssets(in: album, options: addedOptions).enumerateObjects { a, i, _ in map[a.localIdentifier] = base + i }
        return map
    }

    nonisolated private static func albums(in list: PHCollectionList) -> [PHAssetCollection] {
        var out: [PHAssetCollection] = []
        PHCollection.fetchCollections(in: list, options: nil).enumerateObjects { c, _, _ in
            if let album = c as? PHAssetCollection { out.append(album) }
        }
        return out
    }

    nonisolated private static func assets(in album: PHAssetCollection) -> [PHAsset] {
        let result = PHAsset.fetchAssets(in: album, options: imageOptions)
        var out: [PHAsset] = []
        out.reserveCapacity(result.count)
        result.enumerateObjects { a, _, _ in out.append(a) }
        return out
    }

    /// 사진첩 맨 위에 있는 앨범과 폴더. 장수를 정확히 세면 사진이 많을 때 화면이 멈추므로
    /// 사진첩이 알고 있는 어림값만 쓰고, 그것도 뒤에서 읽는다.
    func sources() async -> [SourceInfo] {
        guard status == .authorized else { return [] }
        return await Task.detached(priority: .userInitiated) {
            func rough(_ album: PHAssetCollection) -> Int? {
                album.estimatedAssetCount == NSNotFound ? nil : album.estimatedAssetCount
            }
            var out: [SourceInfo] = []
            PHCollectionList.fetchTopLevelUserCollections(with: nil).enumerateObjects { c, _, _ in
                if let album = c as? PHAssetCollection {
                    out.append(SourceInfo(id: album.localIdentifier, title: album.localizedTitle ?? "이름 없는 앨범", isFolder: false,
                                          photoCount: rough(album)))
                } else if let list = c as? PHCollectionList {
                    let counts = Self.albums(in: list).map(rough)
                    out.append(SourceInfo(id: list.localIdentifier, title: list.localizedTitle ?? "이름 없는 폴더", isFolder: true,
                                          photoCount: counts.contains { $0 == nil } ? nil : counts.compactMap { $0 }.reduce(0, +)))
                }
            }
            return out
        }.value
    }

    func createAlbum(_ title: String) async throws -> String {
        let created = Box<String?>(nil)
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                created.value = req.placeholderForCreatedAssetCollection.localIdentifier
            }, completionHandler: { ok, error in
                if ok {
                    c.resume()
                } else {
                    c.resume(throwing: error ?? CocoaError(.featureUnsupported))
                }
            })
        }
        guard let id = created.value else { throw CocoaError(.featureUnsupported) }
        return id
    }

    func choose(_ id: String) {
        sourceId = id
        UserDefaults.standard.set(id, forKey: "fff.source")
        reload()
    }

    // MARK: 불러오기

    /// 사진 목록은 뒤에서 읽는다 — 수천 장을 화면 쪽에서 훑으면 앱이 멈춘다.
    /// 읽는 중에 또 불리면 끝난 뒤 한 번만 더 읽는다.
    func reload() {
        guard status == .authorized, let sourceId else {
            all = []
            byId = [:]
            return
        }
        if loading {
            again = true
            return
        }
        loading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let (title, found, results, order) = Self.fetch(sourceId)
            await self?.finish(title, found, results, order)
        }
    }

    /// 사진과 함께, 변경 알림을 받으려고 붙잡아 둘 조회 결과도 돌려준다
    nonisolated private static func fetch(_ sourceId: String) -> (String, [PHAsset], [AnyObject], [String: Int]) {
        var order: [String: Int] = [:]
        let albumResult = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [sourceId], options: nil)
        if let album = albumResult.firstObject {
            let result = PHAsset.fetchAssets(in: album, options: imageOptions)
            order = Self.order(album, base: 0)
            return (album.localizedTitle ?? "", list(result), [albumResult, result], order)
        }
        let listResult = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [sourceId], options: nil)
        if let folder = listResult.firstObject {
            // 폴더를 골랐으면 그 안 앨범들의 사진을 한데 모은다.
            // 폴더 안 앨범 목록도 붙잡아 두어야 새 앨범이 생긴 것도 알 수 있다.
            let inside = PHCollection.fetchCollections(in: folder, options: nil)
            var found: [PHAsset] = []
            var results: [AnyObject] = [listResult, inside]
            var base = 0
            inside.enumerateObjects { c, _, _ in
                guard let album = c as? PHAssetCollection else { return }
                let result = PHAsset.fetchAssets(in: album, options: imageOptions)
                order.merge(Self.order(album, base: base)) { a, _ in a }
                // 다른 앨범의 사진끼리는 이웃으로 보지 않게 크게 띄운다
                base += result.count + 1000
                found += list(result)
                results.append(result)
            }
            return (folder.localizedTitle ?? "", found, results, order)
        }
        return ("", [], [], [:])
    }

    nonisolated private static func list(_ result: PHFetchResult<PHAsset>) -> [PHAsset] {
        var out: [PHAsset] = []
        out.reserveCapacity(result.count)
        result.enumerateObjects { a, _, _ in out.append(a) }
        return out
    }

    private func finish(_ title: String, _ found: [PHAsset], _ results: [AnyObject], _ order: [String: Int]) {
        loading = false
        addedOrder = order
        watched = results
        sourceTitle = title
        var seen: [String: PHAsset] = [:]
        var flat: [PHAsset] = []
        for a in found where seen[a.localIdentifier] == nil {
            seen[a.localIdentifier] = a
            flat.append(a)
        }
        // 바뀐 게 없으면 화면을 다시 그리지 않는다
        // (사진 앱에서 찍은 날짜를 고친 것도 바뀐 것이다)
        if flat.map(\.localIdentifier) != all.map(\.localIdentifier) || flat.map(\.creationDate) != all.map(\.creationDate) {
            byId = seen
            all = flat
        }
        resolveKeys()
        let ids = flat.map(\.localIdentifier)
        MetaStore.shared.indexNames(ids)
        MetaStore.shared.sweep(ids)
        if again {
            again = false
            reload()
        }
    }

    // MARK: 앨범에 넣기 (사진 자체는 고치지 않는다 — 앨범에 담기만 한다)

    enum AlbumError: Error {
        case notAlbum

        var text: String { "폴더가 아니라 앨범을 골라야 넣을 수 있어요" }
    }

    /// 따라가는 곳이 앨범인지 확인하고 그 ID 를 준다. 폴더면 사진을 넣을 수 없다.
    func requireAlbum() throws -> String {
        guard let sourceId, PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [sourceId], options: nil).firstObject != nil
        else { throw AlbumError.notAlbum }
        return sourceId
    }

    /// 파일 하나를 사진첩에 저장하고 따라가는 앨범에 넣는다. 새 사진의 로컬 ID 를 준다.
    /// 파일 이름을 원본 이름으로 남긴다 — 사진사별 파일명 규칙이 그 이름을 본다.
    func save(file: URL, name: String, isVideo: Bool) async -> String? {
        guard let albumId = try? requireAlbum() else { return nil }
        let created = Box<String?>(nil)
        let ok: Bool = await withCheckedContinuation { c in
            PHPhotoLibrary.shared().performChanges({
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = name
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: isVideo ? .video : .photo, fileURL: file, options: options)
                if let placeholder = request.placeholderForCreatedAsset {
                    created.value = placeholder.localIdentifier
                    if let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil).firstObject {
                        PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                    }
                }
            }, completionHandler: { success, _ in c.resume(returning: success) })
        }
        return ok ? created.value : nil
    }

    /// 사진첩에 이미 있는 사진을 고른 앨범에 넣는다 (복사하지 않는다). 넣은 사진의 로컬 ID 를 돌려준다.
    func addToAlbum(_ localIds: [String]) async throws -> [String] {
        let albumId = try requireAlbum()
        let found = PHAsset.fetchAssets(withLocalIdentifiers: localIds, options: nil)
        guard found.count > 0 else { return [] }
        var ids: [String] = []
        found.enumerateObjects { a, _, _ in ids.append(a.localIdentifier) }
        let picked = ids
        let ok: Bool = await withCheckedContinuation { c in
            PHPhotoLibrary.shared().performChanges({
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: picked, options: nil)
                if let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil).firstObject {
                    PHAssetCollectionChangeRequest(for: album)?.addAssets(assets)
                }
            }, completionHandler: { success, _ in c.resume(returning: success) })
        }
        return ok ? ids : []
    }

    /// 파일 앱에서 고른 사진을 사진첩에 저장하고 고른 앨범에 넣는다.
    func importFiles(_ urls: [URL], progress: @escaping @MainActor (Int) -> Void) async throws -> Int {
        _ = try requireAlbum()
        var done = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            // 클라우드에 있는 파일은 여기서 내려받는다. 임시 폴더에 복사해 두고 그걸 넘긴다.
            let name = url.lastPathComponent
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-" + name)
            let copied = await Task.detached(priority: .userInitiated) { () -> Bool in
                guard let data = try? Data(contentsOf: url) else { return false }
                return (try? data.write(to: temp)) != nil
            }.value
            guard copied else { continue }
            let saved = await save(file: temp, name: name, isVideo: false)
            try? FileManager.default.removeItem(at: temp)
            if saved != nil {
                done += 1
                progress(done)
            }
        }
        return done
    }

    /// 그 행사로 분류된 사진
    func assets(event id: String) -> [PHAsset] { all.filter { store.record(key(for: $0)).event == id } }

    // MARK: 기록 키

    /// 기기를 바꿔도 같은 사진을 가리키도록 클라우드 ID 를 쓴다. 아직 못 받았으면 로컬 ID 로 임시 키.
    func key(for asset: PHAsset) -> String { key(localId: asset.localIdentifier) }
    func key(localId: String) -> String { keys[localId] ?? "local:" + localId }

    /// 되돌린 기록에 임시 키가 남아 있으면 이미 아는 클라우드 키로 옮긴다
    func adoptKeys() {
        let c = store.catalog
        let old = Set(c.photos.keys).union((c.imported ?? [:]).values).filter { $0.hasPrefix("local:") }
        store.rekey(old.compactMap { from in keys[String(from.dropFirst(6))].map { (from: from, to: $0) } })
    }

    private func resolveKeys() {
        let missing = all.map(\.localIdentifier).filter { keys[$0] == nil }
        guard !missing.isEmpty else { return }
        Task.detached(priority: .utility) { [weak self] in
            let map = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: missing)
            var found: [String: String] = [:]
            for (local, result) in map {
                if case .success(let cloud) = result { found[local] = cloud.stringValue }
            }
            let resolved = found
            await self?.apply(resolved)
        }
    }

    private func apply(_ found: [String: String]) {
        guard !found.isEmpty else { return }
        // 임시 키로 남긴 기록이 있으면 클라우드 키로 옮긴다
        store.rekey(found.map { (from: "local:" + $0.key, to: $0.value) })
        keys.merge(found) { _, new in new }
        if let data = try? JSONEncoder().encode(keys) { try? data.write(to: keysURL, options: .atomic) }
    }

    // MARK: 이미지

    @discardableResult
    func thumbnail(_ asset: PHAsset, side: CGFloat, completion: @escaping (UIImage?) -> Void) -> PHImageRequestID {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        let px = side * UIScreen.main.scale
        return images.requestImage(for: asset, targetSize: CGSize(width: px, height: px), contentMode: .aspectFill, options: o) { image, _ in
            completion(image)
        }
    }

    /// 공유·복사용 원본. iCloud 에만 있으면 내려받는다.
    func original(_ asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { (c: CheckedContinuation<UIImage?, Never>) in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            o.version = .current
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: o) { data, _, _, _ in
                c.resume(returning: data.flatMap { UIImage(data: $0) })
            }
        }
    }

    /// 영상 재생용. iCloud 에만 있으면 내려받는다.
    func playerItem(_ asset: PHAsset) async -> AVPlayerItem? {
        await withCheckedContinuation { (c: CheckedContinuation<AVPlayerItem?, Never>) in
            let o = PHVideoRequestOptions()
            o.isNetworkAccessAllowed = true
            o.deliveryMode = .automatic
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: o) { item, _ in
                c.resume(returning: item)
            }
        }
    }

    /// 영상 원본을 임시 파일로. 편집한 영상이면 편집본을 쓴다.
    func videoFile(_ asset: PHAsset) async -> URL? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let res = resources.first(where: { $0.type == .fullSizeVideo }) ?? resources.first(where: { $0.type == .video })
        else { return nil }
        let ext = (res.originalFilename as NSString).pathExtension.lowercased()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fursuitfryday-\(UUID().uuidString.prefix(8)).\(ext.isEmpty ? "mov" : ext)")
        let o = PHAssetResourceRequestOptions()
        o.isNetworkAccessAllowed = true
        return await withCheckedContinuation { (c: CheckedContinuation<URL?, Never>) in
            PHAssetResourceManager.default().writeData(for: res, toFile: url, options: o) { error in
                c.resume(returning: error == nil ? url : nil)
            }
        }
    }

    /// 공유 시트에 넘길 파일 — 사진은 JPEG 로 바꿔 어느 앱에서나 받게 하고, 영상은 원본 그대로
    func shareFile(_ asset: PHAsset) async -> URL? {
        if asset.mediaType == .video { return await videoFile(asset) }
        guard let image = await original(asset), let data = image.jpegData(compressionQuality: 0.95) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fursuitfryday-\(UUID().uuidString.prefix(8)).jpg")
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
