import Foundation

/// Fichier WAV PCM 16 bits mono (RIFF, petit-boutiste), lisible partout (Fichiers, Mac, PC).
public enum Wav {
    public static func encode(_ samples: [Int16], rate: Int) -> Data {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        d.append(contentsOf: Array("RIFF".utf8))
        u32(36 + bytes)
        d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16)
        u16(1) // PCM
        u16(1) // mono
        u32(rate)
        u32(rate * 2)
        u16(2)
        u16(16)
        d.append(contentsOf: Array("data".utf8))
        u32(bytes)
        for s in samples {
            withUnsafeBytes(of: s.littleEndian) { d.append(contentsOf: $0) }
        }
        return d
    }

    /// Niveau crête en dBFS (-inf pour du silence) : dit tout de suite si le micro a capté quelque chose.
    public static func peakDb(_ samples: [Int16]) -> Double {
        let peak = samples.map { abs(Int($0)) }.max() ?? 0
        return peak == 0 ? -.infinity : 20 * log10(Double(peak) / 32768)
    }
}
