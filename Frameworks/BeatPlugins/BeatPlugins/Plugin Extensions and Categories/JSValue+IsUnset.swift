//
//  JSValue+IsUnset.swift
//  BeatPlugins
//
//  Created by Lauri-Matti Parppei on 31.12.2026.
//

import Foundation

public extension JSValue {
    @objc public var isUnset:Bool {
        return self.isUndefined || self.isNull
    }
}
