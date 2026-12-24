import AcaiCore

struct TypeSpelling {
    let reference: TypeReference
    let difference: DeclaredLanguageDifference

    var preferred: String { candidates.first ?? reference.name }

    var candidates: [String] {
        guard reference.isOptional else { return bases }
        return difference.optionalSpellings.flatMap { spelling in
            bases.map { "\(spelling.prefix)\($0)\(spelling.suffix)" }
        }
    }

    private var bases: [String] {
        let unwrapped = reference.genericArguments.isEmpty
            ? [reference.name]
            : argumentLists.flatMap { sugared($0) + generic($0) + union($0) }
        return unwrapped + difference.referenceWrappers.flatMap { wrapper in
            unwrapped.map { "\(wrapper.prefix)\($0)\(wrapper.suffix)" }
        }
    }

    private var argumentLists: [[String]] {
        reference.genericArguments.reduce([[]]) { lists, argument in
            let spellings = TypeSpelling(reference: argument, difference: difference).candidates
            return lists.flatMap { list in spellings.map { list + [$0] } }
        }
    }

    private func sugared(_ arguments: [String]) -> [String] {
        difference.sugaredCollections.compactMap { collection in
            if reference.name == collection.array, arguments.count == 1 {
                return "[\(arguments[0])]"
            }
            if reference.name == collection.dictionary, arguments.count == 2 {
                return "[\(arguments[0]):\(arguments[1])]"
            }
            return nil
        }
    }

    private func generic(_ arguments: [String]) -> [String] {
        let joined = arguments.joined(separator: ",")
        return difference.genericArgumentBrackets.map { "\(reference.name)\($0.open)\(joined)\($0.close)" }
    }

    private func union(_ arguments: [String]) -> [String] {
        difference.unionSpellings.map { spelling in
            spelling.open + ([reference.name] + arguments).joined(separator: spelling.separator) + spelling.close
        }
    }
}
