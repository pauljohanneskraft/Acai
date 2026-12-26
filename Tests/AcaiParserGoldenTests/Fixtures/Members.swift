import Foundation

final class Journal {
    var entries = 0

    static func open() -> Journal { Journal() }

    @discardableResult
    func append(_ line: String) -> Journal {
        entries += 1
        return self
    }

    func close() {}
}

enum LedgerError: Error {
    case locked
    case overdrawn(by: Int, reason: String)
}

class Ledger {
    static let limit = 100
    static var opened = 0

    let journal = Journal.open()
    private var balance = 0, reserve = 10
    fileprivate var locked = false
    weak var parent: Ledger?
    lazy var note: String = makeNote()
    var totals: [Int] = [1, 2, 3] {
        didSet { journal.append("totals") }
    }

    var available: Int {
        get { balance - reserve }
        set { balance = newValue + reserve }
    }

    init(balance: Int) {
        self.balance = balance
        Ledger.opened += 1
    }

    convenience init() {
        self.init(balance: 0)
    }

    init?(text: String) {
        guard let balance = Int(text) else { return nil }
        self.balance = balance
    }

    deinit {
        journal.close()
    }

    subscript(index: Int) -> Int {
        get { totals[index] }
        set { totals[index] = newValue }
    }

    func deposit(_ amount: Int, into other: Ledger? = nil) throws {
        guard !locked else { throw LedgerError.locked }
        balance += amount
        self.reserve -= amount
        other?.balance = amount
        journal.append("deposit").append("done")
    }

    func settle(reasons: String...) async {
        for reason in reasons {
            journal.append(reason)
        }
        while reserve < Self.limit {
            reserve += 1
        }
        repeat {
            reserve -= 1
        } while reserve > Self.limit
        switch totals.count {
        case 0: note = "empty"
        default: note = "settled"
        }
        do {
            try deposit(reserve, into: parent)
        } catch {
            locked = true
        }
        defer { journal.close() }
        totals.forEach { total in self.balance += total }
    }

    @available(*, deprecated)
    private func makeNote() -> String {
        locked ? "locked" : "open"
    }

    class func total(of ledger: Ledger) -> Int {
        ledger.balance + ledger.reserve
    }
}
