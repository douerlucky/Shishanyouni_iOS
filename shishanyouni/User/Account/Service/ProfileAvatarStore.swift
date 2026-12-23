import UIKit

/// 头像只保存到本机，不与学校账号或服务器共享。
enum ProfileAvatarStore
{
    private static let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("profile-avatar.jpg")

    static func load() -> UIImage?
    {
        (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
    }

    static func save(_ image: UIImage) throws -> UIImage
    {
        let size = CGSize(width: 512, height: 512)
        let thumbnail = UIGraphicsImageRenderer(size: size).image { _ in
            let scale = max(size.width / max(image.size.width, 1), size.height / max(image.size.height, 1))
            let scaledSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(
                x: (size.width - scaledSize.width) / 2, y: (size.height - scaledSize.height) / 2,
                width: scaledSize.width, height: scaledSize.height
            ))
        }
        guard let data = thumbnail.jpegData(compressionQuality: 0.85) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return thumbnail
    }

    /// 退出账号或切换账号时删除本机头像文件（AC-7）。
    static func delete()
    {
        try? FileManager.default.removeItem(at: url)
    }
}
