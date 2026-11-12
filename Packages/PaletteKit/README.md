# PaletteKit 本地兼容版本

本目录基于 [PaletteKit 2.2.0](https://github.com/2dubu/PaletteKit/releases/tag/v2.2.0)，
上游提交 `ab1d68e80a89e000db83bf9a1b3f707a69c5aba0`，保留其 MIT 许可证。

原版最低支持 iOS 17。为了让最低支持 iOS 16 的主 App 可以构建，这里只保留
`PaletteKit` 产品，并进行以下兼容调整：

- 将包的 iOS 构建目标设为 iOS 16；App 的图片取色入口仍仅向 iOS 17 及以上开放。
- `PaletteColor` 的 `ShapeStyle` 扩展标注 iOS 17 可用。
- 静态图片组件使用等价的 sRGB 颜色构造，UIKit 显示比例监听为 iOS 16 提供回退。
- 将许可证作为 Swift Package 资源随应用分发。

这是本地维护的副本，不会自动更新到上游新版本。更新时需要重新核对兼容改动与测试。
