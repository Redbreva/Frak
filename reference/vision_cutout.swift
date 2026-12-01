import Foundation
import Vision
import CoreImage
import AppKit

/// Usage: swift vision_cutout.swift <input_dir_or_file> <output_dir_or_file>
let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift vision_cutout.swift <input_dir_or_file> <output_dir_or_file>\n", stderr)
    exit(1)
}

let inURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])
let fm = FileManager.default
let ciCtx = CIContext()

func cutoutFile(_ src: URL, to dst: URL) throws {
    guard let img = CIImage(contentsOf: src) else {
        throw NSError(domain: "VisionCutout", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to load \(src.path)"])
    }
    let req = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(ciImage: img, options: [:])
    try handler.perform([req])
    guard let obs = req.results?.first, !obs.allInstances.isEmpty else {
        throw NSError(domain: "VisionCutout", code: 3, userInfo: [NSLocalizedDescriptionKey: "No foreground instance found in \(src.lastPathComponent)"])
    }
    let maskPB = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
    let maskCI = CIImage(cvPixelBuffer: maskPB)
    guard let blend = CIFilter(name: "CIBlendWithMask") else {
        throw NSError(domain: "VisionCutout", code: 4, userInfo: [NSLocalizedDescriptionKey: "CIBlendWithMask unavailable"])
    }
    blend.setValue(img, forKey: kCIInputImageKey)
    blend.setValue(CIImage.empty(), forKey: kCIInputBackgroundImageKey)
    blend.setValue(maskCI, forKey: kCIInputMaskImageKey)
    guard let outCI = blend.outputImage?.cropped(to: img.extent),
          let cg = ciCtx.createCGImage(outCI, from: outCI.extent) else {
        throw NSError(domain: "VisionCutout", code: 5, userInfo: [NSLocalizedDescriptionKey: "Failed to render cutout for \(src.lastPathComponent)"])
    }
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "VisionCutout", code: 6, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: dst)
    print("Cut \(src.lastPathComponent) -> \(dst.lastPathComponent) (instances=\(obs.allInstances.count))")
}

var isDir: ObjCBool = false
if fm.fileExists(atPath: inURL.path, isDirectory: &isDir), isDir.boolValue {
    try fm.createDirectory(at: outURL, withIntermediateDirectories: true)
    let files = try fm.contentsOfDirectory(at: inURL, includingPropertiesForKeys: nil)
        .filter { ["png", "jpg", "jpeg", "webp"].contains($0.pathExtension.lowercased()) }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    for file in files {
        let outName = file.deletingPathExtension().lastPathComponent + ".png"
        try cutoutFile(file, to: outURL.appendingPathComponent(outName))
    }
} else {
    try cutoutFile(inURL, to: outURL)
}
