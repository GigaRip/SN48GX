// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import SwiftUI

enum Palette {
    static let panel = Color(red: 0.225, green: 0.230, blue: 0.222)
    /// The greener grey around the display, behind the menu keys and behind the digits.
    static let panelLight = Color(red: 0.315, green: 0.345, blue: 0.335)
    static let recess = Color(red: 0.165, green: 0.175, blue: 0.165)

    static let purple = Color(red: 0.635, green: 0.555, blue: 0.890)
    static let teal = Color(red: 0.270, green: 0.800, blue: 0.800)
    static let cream = Color(red: 0.930, green: 0.915, blue: 0.870)
    /// The alpha letters and CANCEL, printed in a pinker white than the key legends.
    static let letter = Color(red: 0.860, green: 0.790, blue: 0.760)
}
