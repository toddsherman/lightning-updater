import Foundation
@main struct Live {
    static func main() async {
        let result = await ReleaseCheck.fetch()
        print("Live AIT TOY release check:", result)
        if result == .unavailable { exit(1) }
    }
}
