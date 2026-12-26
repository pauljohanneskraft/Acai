#include <stdio.h>

#define LEDGER_LIMIT 100

struct Journal {
    int entries;
    int (*writer)(const char *line);
};

struct Ledger {
    struct Journal journal;
    struct Journal *archive;
    long balance, reserve;
    unsigned int locked : 1;
    int totals[3];
    const char *note;
};

static int opened = 0;
extern struct Ledger *current;
const char *const kTitle = "ledger";

static void journal_append(struct Journal *journal, const char *line);

static void journal_append(struct Journal *journal, const char *line) {
    journal->entries++;
    journal->writer(line);
}

void ledger_init(struct Ledger *ledger, long balance) {
    ledger->balance = balance;
    ledger->reserve = 10;
    ledger->journal.entries = 0;
    ledger->totals[0] = 1;
    opened += 1;
}

int ledger_deposit(struct Ledger *ledger, long amount) {
    if (ledger->locked) {
        return -1;
    }
    ledger->balance += amount;
    ledger->reserve -= amount;
    journal_append(&ledger->journal, "deposit");
    return 0;
}

void ledger_settle(struct Ledger *ledger, int count, ...) {
    struct Journal local = {0};
    while (ledger->reserve < LEDGER_LIMIT) {
        ledger->reserve++;
    }
    do {
        --ledger->reserve;
    } while (ledger->reserve > LEDGER_LIMIT);
    switch (count) {
        case 0:
            ledger->note = "empty";
            break;
        default:
            ledger->note = NULL;
    }
    if (ledger_deposit(ledger, count) != 0) {
        goto failed;
    }
    journal_append(&local, ledger->note ? ledger->note : kTitle);
    printf("%ld\n", (*ledger).balance);
    return;
failed:
    ledger->locked = 1;
}
