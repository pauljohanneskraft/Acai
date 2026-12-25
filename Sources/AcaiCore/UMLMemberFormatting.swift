// UML text formatting for diagram members. Lives in AcaiCore so every renderer (DOT, Mermaid,
// the SwiftUI canvas) shares one definition of how a type reference and member line are spelled.

extension Member {
    public var umlAccessSymbol: String { accessLevel.umlSymbol }

    /// The UML "attribute" compartment line: `<sym> name: Type`.
    public func umlPropertyLine(collectionTypeNames: Set<String> = []) -> String {
        var result = "\(umlAccessSymbol) \(name)"
        if let type {
            result += ": " + type.umlDisplayString(collectionTypeNames: collectionTypeNames)
        }
        return result
    }

    /// The UML "operation" compartment line: `<sym> name(params): ReturnType`.
    public func umlMethodLine(collectionTypeNames: Set<String> = []) -> String {
        let params = parameters.map { parameter -> String in
            var rendered = parameter.internalName
            if let type = parameter.type {
                rendered += ": " + type.umlDisplayString(collectionTypeNames: collectionTypeNames)
            }
            return rendered
        }.joined(separator: ", ")
        var result = "\(umlAccessSymbol) \(name)(\(params))"
        if let type {
            result += ": " + type.umlDisplayString(collectionTypeNames: collectionTypeNames)
        }
        return result
    }
}

extension EnumCase {
    /// The UML enum-case line: `name`, or `name = rawValue` when a raw value is present.
    public var umlCaseLine: String {
        if let rawValue {
            return "\(name) = \(rawValue)"
        }
        return name
    }
}

extension TypeReference {
    /// `Name<Args> *?[n][m]`, with no array suffix for a name in `collectionTypeNames` (`List<T>`).
    public func umlDisplayString(collectionTypeNames: Set<String> = []) -> String {
        var typeString = name
        if !genericArguments.isEmpty {
            typeString += "<" + genericArguments
                .map { $0.umlDisplayString(collectionTypeNames: collectionTypeNames) }
                .joined(separator: ", ") + ">"
        }
        if pointerDepth > 0 { typeString += " " + String(repeating: "*", count: pointerDepth) }
        if isOptional { typeString += "?" }
        if isArray && !collectionTypeNames.contains(name) {
            let dimensions = arrayExtents.isEmpty ? [nil] : arrayExtents
            typeString += dimensions.map { "[\($0.map(String.init) ?? "")]" }.joined()
        }
        return typeString
    }
}

extension GenericParameter {
    /// The parameter as its own language writes it — `out T` where variance is marked and the
    /// language spells it, the bare name otherwise. The keywords are injected, never hardcoded here.
    public func umlDisplayString(varianceKeywords: [Variance: String]) -> String {
        guard let variance, let keyword = varianceKeywords[variance] else { return name }
        return "\(keyword) \(name)"
    }
}
