export class Journal {
    entries = 0;

    static open(): Journal {
        return new Journal();
    }

    append(line: string): this {
        this.entries++;
        return this;
    }

    close(): void {}
}

export class Ledger {
    static readonly limit: number = 100;
    static opened = 0;

    readonly journal: Journal = Journal.open();
    protected balance = 0;
    private reserve: number = 10;
    note?: string;
    owner!: string;
    #secret: number = 1;
    totals: number[] = [1, 2, 3];
    onChange: (total: number) => void = () => {};
    notify = (reason: string): void => {
        this.journal.append(reason);
    };

    constructor(public readonly name: string, balance?: number) {
        this.balance = balance ?? 0;
        Ledger.opened += 1;
    }

    get available(): number {
        return this.balance - this.reserve;
    }

    set available(value: number) {
        this.balance = value + this.reserve;
    }

    deposit(amount: number, other?: Ledger): void {
        if (this.note) {
            throw new Error("locked");
        }
        this.balance += amount;
        this.reserve -= amount;
        other?.settle("deposit");
        this.journal.append("deposit").append("done");
    }

    settle(...reasons: string[]): void {
        for (const reason of reasons) {
            this.journal.append(reason);
        }
        while (this.reserve < Ledger.limit) {
            this.reserve++;
        }
        do {
            --this.reserve;
        } while (this.reserve > Ledger.limit);
        switch (this.totals.length) {
            case 0:
                this.note = "empty";
                break;
            default:
                this.note = undefined;
        }
        try {
            this.deposit(this.reserve);
        } catch (error) {
            this.owner = "nobody";
        } finally {
            this.journal.close();
        }
        reasons.forEach((reason) => this.notify(reason));
    }

    async load({ retries, delay = 1 }: { retries: number; delay?: number }): Promise<number> {
        await Promise.resolve(retries * delay);
        return this.#secret;
    }

    private static total(ledger: Ledger): number {
        const { journal } = ledger;
        return journal.entries + ledger.balance;
    }
}

export let current: Ledger | null = null;

export const openLedger = (name: string): Ledger => {
    current = new Ledger(name);
    return current;
};
