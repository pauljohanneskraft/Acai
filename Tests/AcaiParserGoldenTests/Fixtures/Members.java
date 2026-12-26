package com.example.ledger;

import java.util.ArrayList;
import java.util.List;

class Journal {
    int entries;

    static Journal open() {
        return new Journal();
    }

    Journal append(String line) {
        this.entries++;
        return this;
    }

    void close() {
    }
}

class Ledger {
    static final int LIMIT = 100;
    static int opened;

    public final Journal journal = Journal.open();
    protected long balance, reserve = 10L;
    volatile boolean locked;
    transient String note;
    private int[] totals = {1, 2, 3};

    static {
        opened = 0;
    }

    Ledger() {
        this(0L);
    }

    Ledger(long balance) {
        this.balance = balance;
        opened += 1;
    }

    public synchronized void deposit(long amount) throws IllegalStateException {
        if (locked) {
            throw new IllegalStateException("locked");
        }
        balance += amount;
        this.reserve -= amount;
        journal.append("deposit").append("done");
    }

    protected void settle(String... reasons) {
        for (String reason : reasons) {
            this.journal.append(reason);
        }
        while (reserve < LIMIT) {
            reserve++;
        }
        do {
            --reserve;
        } while (reserve > LIMIT);
        switch (totals.length) {
            case 0:
                note = "empty";
                break;
            default:
                note = null;
        }
        try {
            deposit(reserve);
        } catch (IllegalStateException error) {
            this.locked = true;
        } finally {
            journal.close();
        }
    }

    List<String> audit(Ledger other) {
        List<String> lines = new ArrayList<>();
        lines.add(other.note);
        other.journal.entries = this.journal.entries;
        Runnable task = () -> other.settle("audit");
        task.run();
        return locked ? lines : List.of();
    }

    @Deprecated
    private static long total(Ledger ledger) {
        return ledger.balance + ledger.reserve;
    }
}
