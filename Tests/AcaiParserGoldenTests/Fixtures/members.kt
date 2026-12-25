package com.example.ledger

class Journal {
    var entries: Int = 0

    fun append(line: String): Journal {
        entries += 1
        return this
    }

    fun close() {}
}

object Clock {
    var ticks = 0
    fun now(): Long = 0L
}

open class Ledger {
    val journal: Journal = Journal()
    protected var balance = 0
    private var reserve: Int = 10
    internal var locked: Boolean = false
    var note: String? = null
        private set

    var available: Int
        get() = balance - reserve
        set(value) {
            balance = value + reserve
        }

    init {
        balance = 1
        journal.append("open")
    }

    constructor(balance: Int) {
        this.balance = balance
        Clock.ticks += 1
    }

    fun deposit(amount: Int, other: Ledger? = null) {
        if (locked) {
            throw IllegalStateException("locked")
        }
        balance += amount
        this.reserve -= amount
        other?.note = "deposit"
        other?.settle("deposit")
        journal.append("deposit").append("done")
    }

    fun settle(vararg reasons: String) {
        for (reason in reasons) {
            this.journal.append(reason)
        }
        while (reserve < LIMIT) {
            reserve++
        }
        do {
            reserve--
        } while (reserve > LIMIT)
        note = when (balance) {
            0 -> "empty"
            else -> "settled"
        }
        try {
            deposit(reserve)
        } catch (error: IllegalStateException) {
            locked = true
        } finally {
            journal.close()
        }
        reasons.forEach { reason -> journal.append(reason) }
    }

    suspend fun load(): Long {
        return Clock.now()
    }

    @Deprecated("use settle")
    private fun audit(other: Ledger): Int {
        val seen = other.journal.entries
        return seen + other.balance
    }

    companion object {
        const val LIMIT: Int = 100
    }
}

var opened: Int = 0

fun openLedger(balance: Int): Ledger {
    opened += 1
    return Ledger(balance)
}
