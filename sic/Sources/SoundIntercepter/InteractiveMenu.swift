import Foundation
import Darwin

struct InteractiveMenu {
    static func select(from processes: [AudioProcess], defaultSelected: Set<Int> = []) -> [AudioProcess]? {
        guard !processes.isEmpty else { return [] }

        var original = termios()
        tcgetattr(STDIN_FILENO, &original)
        var raw = original
        raw.c_lflag &= ~tcflag_t(ECHO | ICANON)
        withUnsafeMutablePointer(to: &raw.c_cc) {
            let cc = UnsafeMutableRawPointer($0).assumingMemoryBound(to: cc_t.self)
            cc[Int(VMIN)] = 1
            cc[Int(VTIME)] = 0
        }
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)

        print("\u{1B}[?25l", terminator: "")  // hide cursor
        fflush(stdout)

        var cursor = 0
        var selected = defaultSelected
        var firstRender = true
        let lineCount = processes.count + 1  // header + rows

        func render() {
            if !firstRender {
                print("\u{1B}[\(lineCount)A", terminator: "")  // move back up
            }
            firstRender = false
            print("\r\u{1B}[K↑↓ move  space toggle  Enter confirm")
            for (i, proc) in processes.enumerated() {
                let arrow  = i == cursor ? "▶" : " "
                let check  = selected.contains(i) ? "✓" : " "
                let active = proc.isOutputActive ? "♪ " : "  "
                let name   = proc.name + (proc.bundleID.map { " (\($0))" } ?? "")
                if i == cursor {
                    print("\r\u{1B}[K \(arrow) [\(check)] \(active)\u{1B}[1m\(name)\u{1B}[0m")
                } else {
                    print("\r\u{1B}[K \(arrow) [\(check)] \(active)\(name)")
                }
            }
            fflush(stdout)
        }

        func cleanup() {
            print("\u{1B}[\(lineCount)A", terminator: "")
            for _ in 0..<lineCount { print("\r\u{1B}[K") }
            print("\u{1B}[\(lineCount)A", terminator: "")
            print("\u{1B}[?25h", terminator: "")  // show cursor
            fflush(stdout)
            var t = original
            tcsetattr(STDIN_FILENO, TCSAFLUSH, &t)
        }

        render()

        var result: [AudioProcess]? = nil
        var done = false

        while !done {
            var b: UInt8 = 0
            guard read(STDIN_FILENO, &b, 1) == 1 else { break }

            switch b {
            case 13, 10:  // Enter
                result = selected.sorted().map { processes[$0] }
                done = true
            case 32:  // Space
                if selected.contains(cursor) { selected.remove(cursor) }
                else { selected.insert(cursor) }
                render()
            case 3:  // Ctrl-C
                done = true
            case 27:  // Escape sequence (arrows)
                var seq = [UInt8](repeating: 0, count: 2)
                if read(STDIN_FILENO, &seq, 2) == 2 && seq[0] == 91 {
                    switch seq[1] {
                    case 65: cursor = (cursor - 1 + processes.count) % processes.count; render()
                    case 66: cursor = (cursor + 1) % processes.count; render()
                    default: break
                    }
                }
            default: break
            }
        }

        cleanup()
        return result
    }
}
