#ifndef LEDGER_H
#define LEDGER_H

#include <stddef.h>

/* A C header may mention a class or a namespace in a comment. */

typedef enum {
    ENTRY_CREDIT,
    ENTRY_DEBIT
} EntryKind;

typedef struct Entry {
    EntryKind kind;
    long amount;
    struct Entry *next;
} Entry;

struct Ledger {
    Entry *first;
    size_t count;
    const char *title;
};

extern int ledger_opened;

struct Ledger *ledger_create(const char *title);
void ledger_append(struct Ledger *ledger, const Entry *entry);

static inline size_t ledger_count(const struct Ledger *ledger) {
    return ledger->count;
}

#endif
