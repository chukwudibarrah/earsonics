// EarsonicsCore/PlatformImage.swift
import SwiftUI

// The system's image type: UIImage on iPhone, iPad and Apple TV, NSImage on
// the Mac. Both decode from data and files the same way.
#if canImport(UIKit)
import UIKit
public typealias PlatformImage = UIImage
#else
import AppKit
public typealias PlatformImage = NSImage
#endif

public nonisolated extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}
