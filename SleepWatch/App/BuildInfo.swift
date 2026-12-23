// CI 會在編譯前覆寫這個檔案（見 .github/workflows/build-ios.yml 的 Stamp build info）
enum BuildInfo {
    static let commit = "dev"
    static let run = "0"
}
