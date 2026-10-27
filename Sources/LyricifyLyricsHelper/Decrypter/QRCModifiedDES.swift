// QRC's modified DES, adapted from Lyricify Lyrics Helper/Decrypter/Qrc/DESHelper.cs.
// Copyright 2023 XY Wang, WXRIW. Apache-2.0; see LICENSE and NOTICE.
// This is protocol-specific and intentionally differs from standard DES.
import Foundation

internal enum QRCModifiedDES {
    private static let sboxes: [[UInt8]] = [
        [14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7, 0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8, 4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0, 15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13],
        [15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10, 3, 13, 4, 7, 15, 2, 8, 15, 12, 0, 1, 10, 6, 9, 11, 5, 0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15, 13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9],
        [10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8, 13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1, 13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7, 1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12],
        [7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15, 13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9, 10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4, 3, 15, 0, 6, 10, 10, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14],
        [2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9, 14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6, 4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14, 11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3],
        [12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11, 10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8, 9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6, 4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13],
        [4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1, 13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6, 1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2, 6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12],
        [13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7, 1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2, 7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8, 2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11]
    ]
    private static let keyShifts = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
    private static let keyPermutationC = [56,48,40,32,24,16,8,0,57,49,41,33,25,17,9,1,58,50,42,34,26,18,10,2,59,51,43,35]
    private static let keyPermutationD = [62,54,46,38,30,22,14,6,61,53,45,37,29,21,13,5,60,52,44,36,28,20,12,4,27,19,11,3]
    private static let keyCompression = [13,16,10,23,0,4,2,27,14,5,20,9,22,18,11,3,25,7,15,6,26,19,12,1,40,51,30,36,46,54,29,39,50,44,32,47,43,48,38,55,33,52,45,41,49,35,28,31]
    private static let permutation = [15,6,19,20,28,11,27,16,0,14,22,25,4,17,30,9,1,7,23,13,31,26,2,8,18,12,29,5,21,10,3,24]

    private static func sourceBit(_ bytes: [UInt8], _ bit: Int) -> UInt32 {
        UInt32((bytes[bit / 32 * 4 + 3 - bit % 32 / 8] >> (7 - bit % 8)) & 1)
    }

    /// Caller checks key length; rows contain 16 six-byte round keys.
    static func keySchedule(_ key: [UInt8], encrypt: Bool) -> [[UInt8]] {
        var c: UInt32 = 0, d: UInt32 = 0
        for i in 0..<28 {
            c |= sourceBit(key, keyPermutationC[i]) << (31 - i)
            d |= sourceBit(key, keyPermutationD[i]) << (31 - i)
        }
        var result = Array(repeating: [UInt8](repeating: 0, count: 6), count: 16)
        for i in 0..<16 {
            let shift = keyShifts[i]
            c = ((c << shift) | (c >> (28 - shift))) & 0xfffffff0
            d = ((d << shift) | (d >> (28 - shift))) & 0xfffffff0
            let row = encrypt ? i : 15 - i
            for j in 0..<48 {
                let value = j < 24 ? c : d
                let index = keyCompression[j] - (j < 24 ? 0 : 27)
                result[row][j / 8] |= UInt8((value >> (31 - index)) & 1) << (7 - j % 8)
            }
        }
        return result
    }

    static func tripleSchedule(_ key: [UInt8], encrypt: Bool) -> [[[UInt8]]] {
        let a = Array(key[0..<8]), b = Array(key[8..<16]), c = Array(key[16..<24])
        if encrypt {
            return [keySchedule(a, encrypt: true), keySchedule(b, encrypt: false), keySchedule(c, encrypt: true)]
        }
        return [keySchedule(c, encrypt: false), keySchedule(b, encrypt: true), keySchedule(a, encrypt: false)]
    }

    // Precompute the S-box plus final permutation together. The tables use
    // QRC's deliberately modified S-box values, not standard DES tables.
    private static let spTables: [[UInt32]] = (0..<8).map { box in
        (0..<64).map { value in
            let packed = UInt32(sboxes[box][value]) << (28 - box * 4)
            var result: UInt32 = 0
            for i in 0..<32 {
                result |= ((packed >> (31 - permutation[i])) & 1) << (31 - i)
            }
            return result
        }
    }

    private static func round(_ state: UInt32, _ key: [UInt8]) -> UInt32 {
        func bit(_ index: Int, _ offset: Int) -> UInt32 {
            ((state << index) & 0x80000000) >> offset
        }
        let t1 = bit(31, 0) | ((state & 0xf0000000) >> 1) | bit(4, 5)
            | bit(3, 6) | ((state & 0x0f000000) >> 3) | bit(8, 11)
            | bit(7, 12) | ((state & 0x00f00000) >> 5) | bit(12, 17)
            | bit(11, 18) | ((state & 0x000f0000) >> 7) | bit(16, 23)
        let t2 = bit(15, 0) | ((state & 0x0000f000) << 15) | bit(20, 5)
            | bit(19, 6) | ((state & 0x00000f00) << 13) | bit(24, 11)
            | bit(23, 12) | ((state & 0x000000f0) << 11) | bit(28, 17)
            | bit(27, 18) | ((state & 0x0000000f) << 9) | bit(0, 23)
        let a = UInt8(truncatingIfNeeded: t1 >> 24) ^ key[0]
        let b = UInt8(truncatingIfNeeded: t1 >> 16) ^ key[1]
        let c = UInt8(truncatingIfNeeded: t1 >> 8) ^ key[2]
        let d = UInt8(truncatingIfNeeded: t2 >> 24) ^ key[3]
        let e = UInt8(truncatingIfNeeded: t2 >> 16) ^ key[4]
        let f = UInt8(truncatingIfNeeded: t2 >> 8) ^ key[5]
        @inline(__always) func index(_ value: UInt8) -> Int {
            Int((value & 0x20) | ((value & 0x1f) >> 1) | ((value & 1) << 4))
        }
        return spTables[0][index(a >> 2)]
            | spTables[1][index(((a & 3) << 4) | (b >> 4))]
            | spTables[2][index(((b & 15) << 2) | (c >> 6))]
            | spTables[3][index(c & 63)]
            | spTables[4][index(d >> 2)]
            | spTables[5][index(((d & 3) << 4) | (e >> 4))]
            | spTables[6][index(((e & 15) << 2) | (f >> 6))]
            | spTables[7][index(f & 63)]
    }

    /// Processes one block; caller validates input and schedule dimensions.
    private static func crypt(_ input: [UInt8], schedule: [[UInt8]], output: inout [UInt8]) {
        var state: [UInt32] = [0, 0]
        for row in 0..<2 {
            for i in 0..<32 {
                let source = (row == 0 ? 57 : 56) - (i % 8) * 8 + (i / 8) * 2
                state[row] |= sourceBit(input, source) << (31 - i)
            }
        }
        for i in 0..<15 {
            let t = state[1]
            state[1] = round(state[1], schedule[i]) ^ state[0]
            state[0] = t
        }
        state[0] = round(state[1], schedule[15]) ^ state[0]
        for byte in 0..<8 {
            output[byte] = 0
            let b = (byte + 4) % 8
            for i in 0..<4 {
                output[byte] |= UInt8((state[1] >> (31 - (b + i * 8))) & 1) << (7 - i * 2)
                output[byte] |= UInt8((state[0] >> (31 - (b + i * 8))) & 1) << (6 - i * 2)
            }
        }
    }

    static func crypt(_ input: [UInt8], schedule: [[UInt8]]) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: 8)
        crypt(input, schedule: schedule, output: &output)
        return output
    }

    /// Keep block buffers and the expanded schedules for the whole payload.
    static func decryptBlocks(_ input: [UInt8], schedule: [[[UInt8]]]) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: input.count)
        var block = [UInt8](repeating: 0, count: 8)
        var first = [UInt8](repeating: 0, count: 8)
        var second = [UInt8](repeating: 0, count: 8)
        var third = [UInt8](repeating: 0, count: 8)
        for offset in stride(from: 0, to: input.count, by: 8) {
            for i in 0..<8 { block[i] = input[offset + i] }
            crypt(block, schedule: schedule[0], output: &first)
            crypt(first, schedule: schedule[1], output: &second)
            crypt(second, schedule: schedule[2], output: &third)
            for i in 0..<8 { output[offset + i] = third[i] }
        }
        return output
    }

    static func tripleCrypt(_ input: [UInt8], schedule: [[[UInt8]]]) -> [UInt8] {
        crypt(crypt(crypt(input, schedule: schedule[0]), schedule: schedule[1]), schedule: schedule[2])
    }
}
