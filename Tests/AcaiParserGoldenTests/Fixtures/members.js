class Journal {
    entries = 0;

    static open() {
        return new Journal();
    }

    append(line) {
        this.entries++;
        return this;
    }

    close() {}
}

class Ledger {
    static limit = 100;
    static opened = 0;

    journal = Journal.open();
    #reserve = 10;
    totals = [1, 2, 3];
    notify = (reason) => {
        this.journal.append(reason);
    };

    constructor(name, balance = 0) {
        this.name = name;
        this.balance = balance;
        this.parent = null;
        Ledger.opened += 1;
    }

    get available() {
        return this.balance - this.#reserve;
    }

    set available(value) {
        this.balance = value + this.#reserve;
    }

    deposit(amount, other) {
        if (this.locked) {
            throw new Error("locked");
        }
        this.balance += amount;
        this.#reserve -= amount;
        other?.settle("deposit");
        other.parent = this;
        this.journal.append("deposit").append("done");
    }

    settle(...reasons) {
        for (const reason of reasons) {
            this.journal.append(reason);
        }
        while (this.#reserve < Ledger.limit) {
            this.#reserve++;
        }
        do {
            --this.#reserve;
        } while (this.#reserve > Ledger.limit);
        switch (this.totals.length) {
            case 0:
                this.note = "empty";
                break;
            default:
                this.note = null;
        }
        try {
            this.deposit(this.#reserve, this.parent);
        } catch (error) {
            this.locked = true;
        } finally {
            this.journal.close();
        }
        reasons.forEach((reason) => this.notify(reason));
    }

    async load({ retries, delay = 1 }) {
        await Promise.resolve(retries * delay);
        return this.totals;
    }

    static #total(ledger) {
        const { journal } = ledger;
        return journal.entries + ledger.balance;
    }
}

let current = null;

const openLedger = (name) => {
    current = new Ledger(name);
    return current;
};
