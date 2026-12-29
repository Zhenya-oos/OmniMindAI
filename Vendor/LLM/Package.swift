// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LLM",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "LLM", targets: ["LLM"])],
    targets: [
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b11556/llama-b11556-xcframework.zip",
            checksum: "d7b4cf441bd8958c7ffbb5a6ef82a3302cfd8a5d330f2ed081ecf69b6e2a0f41"
        ),
        .target(name: "LlamaChat", dependencies: ["llama"],
                publicHeadersPath: "include", cxxSettings: [.headerSearchPath("vendor")],
                linkerSettings: [.linkedLibrary("c++")]),
        .target(name: "LLM", dependencies: ["llama", "LlamaChat"])
    ],
    cxxLanguageStandard: .cxx17
)
