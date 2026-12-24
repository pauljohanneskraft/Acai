import SwiftDiagnostics
import SwiftIfConfig
import SwiftSyntax

final class ManifestBuildConfiguration: BuildConfiguration {

    /// A version check is answered by the manifest's toolchain, so asking leaves the `#if` unsettled.
    private(set) var askedForVersion = false

    private var probedModules: Set<String> {
        [
            "PackageDescription", "Foundation", "AppKit", "UIKit", "SwiftUI", "Combine",
            "Observation", "CoreGraphics", "Darwin", "ObjectiveC", "Glibc", "Musl",
            "WinSDK", "Android", "XCTest", "Testing", "Compression", "CryptoKit"
        ]
    }

    private var availableAppleModules: Set<String> {
        var modules: Set<String> = []
        #if canImport(AppKit)
        modules.insert("AppKit")
        #endif
        #if canImport(UIKit)
        modules.insert("UIKit")
        #endif
        #if canImport(SwiftUI)
        modules.insert("SwiftUI")
        #endif
        #if canImport(Combine)
        modules.insert("Combine")
        #endif
        #if canImport(Observation)
        modules.insert("Observation")
        #endif
        #if canImport(CoreGraphics)
        modules.insert("CoreGraphics")
        #endif
        #if canImport(CryptoKit)
        modules.insert("CryptoKit")
        #endif
        #if canImport(ObjectiveC)
        modules.insert("ObjectiveC")
        #endif
        return modules
    }

    private var availablePlatformModules: Set<String> {
        var modules: Set<String> = ["PackageDescription"]
        #if canImport(Foundation)
        modules.insert("Foundation")
        #endif
        #if canImport(Darwin)
        modules.insert("Darwin")
        #endif
        #if canImport(Glibc)
        modules.insert("Glibc")
        #endif
        #if canImport(Musl)
        modules.insert("Musl")
        #endif
        #if canImport(WinSDK)
        modules.insert("WinSDK")
        #endif
        #if canImport(Android)
        modules.insert("Android")
        #endif
        #if canImport(Compression)
        modules.insert("Compression")
        #endif
        return modules
    }

    private var availableTestingModules: Set<String> {
        var modules: Set<String> = []
        #if canImport(XCTest)
        modules.insert("XCTest")
        #endif
        #if canImport(Testing)
        modules.insert("Testing")
        #endif
        return modules
    }

    private var availableModules: Set<String> {
        availableAppleModules.union(availablePlatformModules).union(availableTestingModules)
    }

    private var targetOSNames: Set<String> {
        #if os(macOS)
        ["macOS", "OSX"]
        #elseif os(iOS)
        ["iOS"]
        #elseif os(tvOS)
        ["tvOS"]
        #elseif os(watchOS)
        ["watchOS"]
        #elseif os(visionOS)
        ["visionOS"]
        #elseif os(Linux)
        ["Linux"]
        #elseif os(Windows)
        ["Windows"]
        #elseif os(Android)
        ["Android"]
        #elseif os(WASI)
        ["WASI"]
        #elseif os(FreeBSD)
        ["FreeBSD"]
        #elseif os(OpenBSD)
        ["OpenBSD"]
        #else
        []
        #endif
    }

    private var targetArchitectureNames: Set<String> {
        #if arch(x86_64)
        ["x86_64"]
        #elseif arch(arm64)
        ["arm64"]
        #elseif arch(arm)
        ["arm"]
        #elseif arch(i386)
        ["i386"]
        #elseif arch(powerpc64)
        ["powerpc64"]
        #elseif arch(powerpc64le)
        ["powerpc64le"]
        #elseif arch(s390x)
        ["s390x"]
        #elseif arch(wasm32)
        ["wasm32"]
        #else
        []
        #endif
    }

    private var targetEnvironmentNames: Set<String> {
        #if targetEnvironment(simulator)
        ["simulator"]
        #elseif targetEnvironment(macCatalyst)
        ["macabi", "macCatalyst"]
        #else
        []
        #endif
    }

    private var objectFileFormat: String {
        #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        "MachO"
        #elseif os(Windows)
        "COFF"
        #elseif os(WASI)
        "Wasm"
        #else
        "ELF"
        #endif
    }

    func isCustomConditionSet(name: String) throws -> Bool {
        throw ManifestConditionError.cannotAnswer(condition: name)
    }

    func hasFeature(name: String) throws -> Bool {
        throw ManifestConditionError.cannotAnswer(condition: "hasFeature(\(name))")
    }

    func hasAttribute(name: String) throws -> Bool {
        throw ManifestConditionError.cannotAnswer(condition: "hasAttribute(\(name))")
    }

    func canImport(importPath: [(TokenSyntax, String)], version: CanImportVersion) throws -> Bool {
        guard case .unversioned = version, let module = importPath.first?.1, importPath.count == 1 else {
            throw ManifestConditionError.cannotAnswer(
                condition: "canImport(\(importPath.map(\.1).joined(separator: ".")))"
            )
        }
        guard probedModules.contains(module) else {
            throw ManifestConditionError.cannotAnswer(condition: "canImport(\(module))")
        }
        return availableModules.contains(module)
    }

    func isActiveTargetOS(name: String) throws -> Bool {
        targetOSNames.contains(name)
    }

    func isActiveTargetArchitecture(name: String) throws -> Bool {
        targetArchitectureNames.contains(name)
    }

    func isActiveTargetEnvironment(name: String) throws -> Bool {
        targetEnvironmentNames.contains(name)
    }

    func isActiveTargetRuntime(name: String) throws -> Bool {
        #if canImport(ObjectiveC)
        name == "_ObjC"
        #else
        name == "_Native"
        #endif
    }

    func isActiveTargetPointerAuthentication(name: String) throws -> Bool {
        throw ManifestConditionError.cannotAnswer(condition: "_ptrauth(\(name))")
    }

    func isActiveTargetObjectFormat(name: String) throws -> Bool {
        name == objectFileFormat
    }

    var targetPointerBitWidth: Int { MemoryLayout<UnsafeRawPointer>.size * 8 }

    var targetAtomicBitWidths: [Int] {
        targetPointerBitWidth >= 64 ? [8, 16, 32, 64] : [8, 16, 32]
    }

    var endianness: Endianness {
        UInt16(1).littleEndian == UInt16(1) ? .little : .big
    }

    var languageVersion: VersionTuple {
        askedForVersion = true
        return VersionTuple(6)
    }

    var compilerVersion: VersionTuple {
        askedForVersion = true
        return VersionTuple(6)
    }
}

enum ManifestConditionError: Error, CustomStringConvertible {
    case cannotAnswer(condition: String)

    var description: String {
        switch self {
        case .cannotAnswer(let condition):
            "`\(condition)` cannot be evaluated without a Swift compiler"
        }
    }
}

final class UnsettledConditionFinder: SyntaxVisitor {
    private(set) var unfollowedNames: [String: String] = [:]
    private(set) var packageCallReason: String?

    override func visit(_ node: IfConfigDeclSyntax) -> SyntaxVisitorContinueKind {
        guard let reason = node.unsettledReason else { return .visitChildren }
        let names = ManifestNames(node).all
        if names.contains("Package") || node.isInsidePackageCall {
            packageCallReason = packageCallReason ?? "the Package(...) initializer depends on \(reason)"
        }
        for name in names where unfollowedNames[name] == nil {
            unfollowedNames[name] = "`\(name)` depends on \(reason)"
        }
        return .visitChildren
    }
}

extension IfConfigDeclSyntax {
    fileprivate var unsettledReason: String? {
        let configuration = ManifestBuildConfiguration()
        let diagnostics = activeClause(in: configuration).diagnostics
        let condition = "`#if \(clauses.first?.condition?.excerpt ?? "")`"
        if let error = diagnostics.first(where: { $0.diagMessage.severity == .error }) {
            return "\(condition), which cannot be evaluated: \(error.diagMessage.message)"
        }
        guard configuration.askedForVersion else { return nil }
        return "\(condition), whose answer depends on the version of the toolchain that runs the manifest"
    }

    fileprivate var isInsidePackageCall: Bool {
        sequence(first: Syntax(self), next: \.parent).contains {
            $0.as(FunctionCallExprSyntax.self)?.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
                == "Package"
        }
    }
}
