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
        var result = FileMetadata(sections: [FileMetadata.general(fresh), MetadataSection(title: String(localized: "File System"), fields: [
            MetadataField(name: String(localized: "Volume"), value: values.volumeName ?? String(localized: "Unavailable")),
            MetadataField(name: String(localized: "Filesystem"), value: values.volumeLocalizedFormatDescription ?? String(localized: "Unavailable")),
            MetadataField(name: String(localized: "Permissions (POSIX)"), value: mode ?? String(localized: "Unavailable")),
            MetadataField(name: String(localized: "Owner"), value: attributes[.ownerAccountName] as? String ?? String(localized: "Unavailable"))
        ])])
        // A URL's type may describe a symlink target. Never read that target or
        // trigger a cloud download just because selection changed.
        guard !fresh.isDirectory, !fresh.isSymbolicLink else { return result }
        guard values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus == .current || values.ubiquitousItemDownloadingStatus == .downloaded else {
            result.notice = String(localized: "Content metadata requires a local copy. Use Download from iCloud, then select the item again.")
            return result
        }
        try Task.checkCancellation()
        let type = values.contentType ?? item.contentType.flatMap(UTType.init)
        do {
            if type?.conforms(to: .image) == true { result.sections.append(try image(url)) }
            else if type?.conforms(to: .pdf) == true { result.sections.append(try pdf(url)) }
            else if type?.conforms(to: .audiovisualContent) == true { result.sections += try await media(url) }
        } catch is CancellationError { throw CancellationError() }
        catch { result.notice = String(localized: "Content metadata unavailable: \(error.localizedDescription)") }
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
        add(String(localized: "Width (pixels)"), properties[kCGImagePropertyPixelWidth]); add(String(localized: "Height (pixels)"), properties[kCGImagePropertyPixelHeight])
        if let type = CGImageSourceGetType(source) { add(String(localized: "Format"), UTType(type as String)?.localizedDescription ?? (type as String)) }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        add(String(localized: "Camera make"), tiff?[kCGImagePropertyTIFFMake]); add(String(localized: "Camera model"), tiff?[kCGImagePropertyTIFFModel])
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        add(String(localized: "EXIF captured"), exif?[kCGImagePropertyExifDateTimeOriginal])
        add(String(localized: "EXIF exposure (s)"), exif?[kCGImagePropertyExifExposureTime]); add(String(localized: "EXIF aperture"), exif?[kCGImagePropertyExifFNumber])
        add(String(localized: "EXIF ISO"), exif?[kCGImagePropertyExifISOSpeedRatings]); add(String(localized: "EXIF focal length (mm)"), exif?[kCGImagePropertyExifFocalLength])
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        if let lat = gps?[kCGImagePropertyGPSLatitude], let lon = gps?[kCGImagePropertyGPSLongitude] {
            add(String(localized: "GPS latitude"), "\(lat) \(gps?[kCGImagePropertyGPSLatitudeRef] ?? "")")
            add(String(localized: "GPS longitude"), "\(lon) \(gps?[kCGImagePropertyGPSLongitudeRef] ?? "")")
        }
        return MetadataSection(title: String(localized: "Image"), fields: fields)
    }

    private func pdf(_ url: URL) throws -> MetadataSection {
        guard let document = CGPDFDocument(url as CFURL) else { throw CocoaError(.fileReadCorruptFile) }
        guard document.isUnlocked else { return MetadataSection(title: String(localized: "PDF"), fields: [MetadataField(name: String(localized: "Status"), value: String(localized: "Password protected; page count unavailable"))]) }
        var major: Int32 = 0, minor: Int32 = 0
        document.getVersion(majorVersion: &major, minorVersion: &minor)
        return MetadataSection(title: String(localized: "PDF"), fields: [MetadataField(name: String(localized: "Page count"), value: String(document.numberOfPages)),
            MetadataField(name: String(localized: "PDF version"), value: "\(major).\(minor)")])
    }

    private func media(_ url: URL) async throws -> [MetadataSection] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        return try await withTaskCancellationHandler {
            var sections: [MetadataSection] = []
            let duration = try? await asset.load(.duration).seconds
            let durationFields = duration.flatMap { value in
                value.isFinite && value >= 0 ? [MetadataField(name: String(localized: "Duration (s)"), value: String(format: "%.3f", value))] : nil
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
                        fields.append(MetadataField(name: String(localized: "Codec"), value: String(bytes: bytes, encoding: .ascii) ?? String(code)))
                        if mediaType == .audio, let audio = CMAudioFormatDescriptionGetStreamBasicDescription(description) {
                            fields.append(MetadataField(name: String(localized: "Sample rate (Hz)"), value: String(format: "%.0f", audio.pointee.mSampleRate)))
                        }
                    }
                    if mediaType == .video {
                        if let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                            let oriented = CGRect(origin: .zero, size: size).applying(transform).size
                            if oriented.width.isFinite, oriented.height.isFinite,
                               oriented.width > 0, oriented.height > 0, oriented.width < 1_000_000_000, oriented.height < 1_000_000_000 {
                                fields.append(MetadataField(name: String(localized: "Resolution"), value: String(localized: "\(Int(oriented.width)) × \(Int(oriented.height))")))
                            }
                        }
                        if let fps = try? await track.load(.nominalFrameRate), fps.isFinite && fps > 0 {
                            fields.append(MetadataField(name: String(localized: "FPS (nominal)"), value: String(format: "%.3f", fps)))
                        }
                        if let rate = try? await track.load(.estimatedDataRate), rate.isFinite && rate > 0 {
                            fields.append(MetadataField(name: String(localized: "Bitrate (estimated bps)"), value: String(format: "%.0f", rate)))
                        }
                    }
                    try Task.checkCancellation()
                    if fields.isEmpty { fields.append(MetadataField(name: String(localized: "Status"), value: String(localized: "Track metadata unavailable"))) }
                    sections.append(MetadataSection(title: (mediaType == .video ? String(localized: "Video") : String(localized: "Audio")) + (tracks.count > 1 ? " \(index + 1)" : ""), fields: fields))
                }
            }
            if sections.isEmpty { throw CocoaError(.fileReadCorruptFile) }
            return sections
        } onCancel: { asset.cancelLoading() }
    }
}
