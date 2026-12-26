#include <string>
#include <vector>

class Journal {
public:
    int entries = 0;

    static Journal open() {
        return Journal();
    }

    Journal &append(const std::string &line) {
        ++entries;
        return *this;
    }

    void close() noexcept {}
};

class Ledger {
public:
    static constexpr int limit = 100;
    static int opened;

    Ledger() : Ledger(0) {}
    explicit Ledger(long balance) : balance(balance), reserve{10} {
        opened += 1;
    }
    Ledger(const Ledger &other) = delete;
    ~Ledger() {
        journal.close();
    }

    void deposit(long amount, Ledger *other = nullptr);
    void settle(const std::vector<std::string> &reasons);
    long operator[](int index) const { return totals[index]; }
    Ledger &operator+=(long amount) {
        this->balance += amount;
        return *this;
    }

protected:
    Journal journal;
    mutable std::string note;

private:
    long balance, reserve;
    bool locked = false;
    std::vector<long> totals{1, 2, 3};
    friend class Auditor;
};

int Ledger::opened = 0;

void Ledger::deposit(long amount, Ledger *other) {
    if (locked) {
        throw std::string("locked");
    }
    balance += amount;
    this->reserve -= amount;
    if (other != nullptr) {
        other->note = "deposit";
        other->settle({});
    }
    journal.append("deposit").append("done");
}

void Ledger::settle(const std::vector<std::string> &reasons) {
    for (const auto &reason : reasons) {
        this->journal.append(reason);
    }
    while (reserve < limit) {
        reserve++;
    }
    do {
        --reserve;
    } while (reserve > limit);
    switch (totals.size()) {
        case 0:
            note = "empty";
            break;
        default:
            note = "settled";
    }
    try {
        deposit(reserve);
    } catch (const std::string &error) {
        locked = true;
    }
    auto notify = [this](const std::string &reason) { journal.append(reason); };
    notify(note);
    Journal *archive = new Journal();
    archive->close();
    delete archive;
}
