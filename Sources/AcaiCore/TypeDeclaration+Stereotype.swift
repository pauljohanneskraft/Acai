import Foundation

extension TypeDeclaration {

    /// When one of the type's annotations is a known marker (e.g. `@Entity` → `entity`), that
    /// stereotype wins over the kind-based one. The annotation → stereotype map is supplied by the
    /// language's `LanguageConfiguration`; pass `[:]` to use kind-based stereotypes only.
    public func stereotype(annotationStereotypes: [String: String] = [:]) -> String? {
        for annotation in annotations {
            if let stereotype = annotationStereotypes[annotation.matchKey] {
                return stereotype
            }
        }
        return kind.stereotypeString
    }
}
