import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

protocol MetadataProviding: Sendable {
    func metadata(for item: FileItem) async throws -> FileMetadata
}

/// Reads only the selected entry. No pixel decoding, playback, folder traversal,
/// hashing, source writes or whole-file Data allocation occurs here.
actor MetadataService: MetadataProviding {
    func metadata(for item: FileItem) async throws -> FileMetadata {
        try Task.checkCancellation()
        guard item.url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        var url = item.url
        url.removeAllCachedResourceValues()
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
            .creationDateKey, .contentModificationDateKey, .contentTypeKey, .volumeNameKey,
            .volumeLocalizedFormatDescriptionKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let fresh = FileItem(url: url, name: url.lastPathComponent, fileExtension: url.pathExtension.isEmpty ? nil : url.pathExtension,
            isDirectory: values.isDirectory ?? item.isDirectory, size: values.fileSize.map(Int64.init),
            creationDate: values.creationDate, modificationDate: values.contentModificationDate,
            contentType: values.contentType?.identifier, isHidden: item.isHidden, isPackage: item.isPackage,
            isSymbolicLink: values.isSymbolicLink ?? item.isSymbolicLink, metadataUnavailable: false)
        let mode = (attributes[.posixPermissions] as? NSNumber).map { String(format: "%04o", $0.uint16Value) }
        var result = FileMetadata(sections: [FileMetadata.general(fresh), MetadataSection(title: "File System", fields: [
            MetadataField(name: "Volume", value: values.volumeName ?? "Unavailable"),
            MetadataField(name: "Filesystem", value: values.volumeLocalizedFormatDescription ?? "Unavailable"),
            MetadataField(name: "Permissions (POSIX)", value: mode ?? "Unavailable"),
            MetadataField(name: "Owner", value: attributes[.ownerAccountName] as? String ?? "Unavailable")
        ])])
        // A URL's type may describe a symlink target. Never read that target or
        // trigger a cloud download just because selection changed.
        guard !fresh.isDirectory, !fresh.isSymbolicLink else { return result }
        guard values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus == .current || values.ubiquitousItemDownloadingStatus == .downloaded else {
            result.notice = "Content metadata requires a local copy. Use Download from iCloud, then select the item again."
            return result
        }
        try Task.checkCancellation()
        let type = values.contentType ?? item.contentType.flatMap(UTType.init)
        do {
            if type?.conforms(to: .image) == true { result.sections.append(try image(url)) }
            else if type?.conforms(to: .pdf) == true { result.sections.append(try pdf(url)) }
            else if type?.conforms(to: .audiovisualContent) == true { result.sections += try await media(url) }
        } catch is CancellationError { throw CancellationError() }
        catch { result.notice = "Content metadata unavailable: \(error.localizedDescription)" }
        try Task.checkCancellation()
        return result
    }

    private func image(_ url: URL) throws -> MetadataSection {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var fields: [MetadataField] = []
        func add(_ name: String, _ value: Any?) { if let value { fields.append(MetadataField(name: name, value: String(describing: value))) } }
        add("Width (pixels)", properties[kCGImagePropertyPixelWidth]); add("Height (pixels)", properties[kCGImagePropertyPixelHeight])
        if let type = CGImageSourceGetType(source) { add("Format", UTType(type as String)?.localizedDescription ?? (type as String)) }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        add("Camera make", tiff?[kCGImagePropertyTIFFMake]); add("Camera model", tiff?[kCGImagePropertyTIFFModel])
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        add("EXIF captured", exif?[kCGImagePropertyExifDateTimeOriginal])
        add("EXIF exposure (s)", exif?[kCGImagePropertyExifExposureTime]); add("EXIF aperture", exif?[kCGImagePropertyExifFNumber])
        add("EXIF ISO", exif?[kCGImagePropertyExifISOSpeedRatings]); add("EXIF focal length (mm)", exif?[kCGImagePropertyExifFocalLength])
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        if let lat = gps?[kCGImagePropertyGPSLatitude], let lon = gps?[kCGImagePropertyGPSLongitude] {
            add("GPS latitude", "\(lat) \(gps?[kCGImagePropertyGPSLatitudeRef] ?? "")")
            add("GPS longitude", "\(lon) \(gps?[kCGImagePropertyGPSLongitudeRef] ?? "")")
        }
        return MetadataSection(title: "Image", fields: fields)
    }

    private func pdf(_ url: URL) throws -> MetadataSection {
        guard let document = CGPDFDocument(url as CFURL) else { throw CocoaError(.fileReadCorruptFile) }
        guard document.isUnlocked else { return MetadataSection(title: "PDF", fields: [MetadataField(name: "Status", value: "Password protected; page count unavailable")]) }
        var major: Int32 = 0, minor: Int32 = 0
        document.getVersion(majorVersion: &major, minorVersion: &minor)
        return MetadataSection(title: "PDF", fields: [MetadataField(name: "Page count", value: String(document.numberOfPages)),
            MetadataField(name: "PDF version", value: "\(major).\(minor)")])
    }

    private func media(_ url: URL) async throws -> [MetadataSection] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        return try await withTaskCancellationHandler {
            var sections: [MetadataSection] = []
            let duration = try? await asset.load(.duration).seconds
            let durationFields = duration.flatMap { value in
                value.isFinite && value >= 0 ? [MetadataField(name: "Duration (s)", value: String(format: "%.3f", value))] : nil
            } ?? []
            for mediaType in [AVMediaType.video, .audio] {
                let tracks = try await asset.loadTracks(withMediaType: mediaType)
                for (index, track) in tracks.enumerated() {
                    try Task.checkCancellation()
                    var fields = durationFields
                    let descriptions = (try? await track.load(.formatDescriptions)) ?? []
                    if let description = descriptions.first {
                        let code = CMFormatDescriptionGetMediaSubType(description)
                        let bytes: [UInt8] = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
                        fields.append(MetadataField(name: "Codec", value: String(bytes: bytes, encoding: .ascii) ?? String(code)))
                        if mediaType == .audio, let audio = CMAudioFormatDescriptionGetStreamBasicDescription(description) {
                            fields.append(MetadataField(name: "Sample rate (Hz)", value: String(format: "%.0f", audio.pointee.mSampleRate)))
                        }
                    }
                    if mediaType == .video {
                        if let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                            let oriented = CGRect(origin: .zero, size: size).applying(transform).size
                            if oriented.width.isFinite, oriented.height.isFinite,
                               oriented.width > 0, oriented.height > 0, oriented.width < 1_000_000_000, oriented.height < 1_000_000_000 {
                                fields.append(MetadataField(name: "Resolution", value: "\(Int(oriented.width)) × \(Int(oriented.height))"))
                            }
                        }
                        if let fps = try? await track.load(.nominalFrameRate), fps.isFinite && fps > 0 {
                            fields.append(MetadataField(name: "FPS (nominal)", value: String(format: "%.3f", fps)))
                        }
                        if let rate = try? await track.load(.estimatedDataRate), rate.isFinite && rate > 0 {
                            fields.append(MetadataField(name: "Bitrate (estimated bps)", value: String(format: "%.0f", rate)))
                        }
                    }
                    try Task.checkCancellation()
                    if fields.isEmpty { fields.append(MetadataField(name: "Status", value: "Track metadata unavailable")) }
                    sections.append(MetadataSection(title: "\(mediaType == .video ? "Video" : "Audio")\(tracks.count > 1 ? " \(index + 1)" : "")", fields: fields))
                }
            }
            if sections.isEmpty { throw CocoaError(.fileReadCorruptFile) }
            return sections
        } onCancel: { asset.cancelLoading() }
    }
}
