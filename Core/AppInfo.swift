import CoreImage.CIFilterBuiltins
import SwiftUI

/// Who made the app, its license and where to find everything about it.
enum AppInfo {
    static let developer = "Niklas Ratka"
    static let copyright = "Copyright © 2026 Niklas Ratka"
    static let license = "GNU General Public License v3.0"
    /// A binary under the GPL has to say where its source is.
    static let source = URL(string: "https://github.com/Rdiger-36/GiggleTube")!
    static let issues = URL(string: "https://github.com/Rdiger-36/GiggleTube/issues")!
    static let support = URL(string: "https://ko-fi.com/rdiger36")!
    static let licenseText = URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!
    static let server = URL(string: "https://github.com/Pelski/ytzero")!
    static let serverAuthor = "Mateusz Pełka"
    static let sponsorBlock = URL(string: "https://sponsor.ajay.app")!
    static let deArrow = URL(string: "https://dearrow.ajay.app")!
    static let dataLicense = URL(string: "https://creativecommons.org/licenses/by-nc-sa/4.0/")!

    /// The notice the license asks for. It stays in English, because only that wording counts.
    static let notice = """
        GiggleTube
        Copyright (C) 2026 Niklas Ratka

        This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

        This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.

        You should have received a copy of the GNU General Public License along with this program. If not, see https://www.gnu.org/licenses/.
        """

    /// The version and the build, such as "0.1.0 (1)".
    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    /// Draws an address as a QR code.
    static func code(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
