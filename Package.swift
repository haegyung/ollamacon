// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.  

import PackageDescription  

let package = Package(  
    name: "Ollamacon",  
    platforms: [  
        .macOS(.v13)  
    ],  
    products: [  
        .executable(  
            name: "Ollamacon",  
            targets: ["Ollamacon"]  
        )  
    ],
    dependencies: [
        // UI Enhancement Libraries
        .package(url: "https://github.com/siteline/SwiftUI-Introspect", from: "1.0.0"),
        .package(url: "https://github.com/kean/NukeUI", from: "0.8.0"),
        .package(url: "https://github.com/pointfreeco/swiftui-navigation", from: "1.0.0"),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.0.0"),
        .package(url: "https://github.com/nalexn/ViewInspector", from: "0.9.0"),
    ],
    targets: [  
        .executableTarget(  
            name: "Ollamacon",  
            dependencies: [
                .product(name: "SwiftUIIntrospect", package: "SwiftUI-Introspect"),
                .product(name: "NukeUI", package: "NukeUI"),
                .product(name: "SwiftUINavigation", package: "swiftui-navigation"),
                .product(name: "Dependencies", package: "swift-dependencies"),
            ],
            path: "Sources"  
        )  
    ]  
)  
