package com.example.graph

typealias Index<T> = Map<String, List<Tree<T>>>

annotation class Tracked(val label: String)

fun interface Visitor<in T, out R> {
    fun visit(value: T): R
}

interface Entity {
    val id: String
}

open class Tree<T : Comparable<T>> {
    var value: T? = null
    var children: Map<String, List<Tree<T>>> = mapOf()
    var pinned: Map.Entry<String, T?>? = null
    var transform: ((T, Int) -> Tree<T>)? = null

    class Builder<T : Comparable<T>> {
        var root: Tree<T>? = null

        inner class Cursor {
            var depth: Int = 0

            fun descend(): Int = depth
        }

        enum class Direction { UP, DOWN }

        fun build(): Tree<T>? = root
    }

    interface Listener {
        fun changed(tree: Tree<*>)
    }

    fun <R> accept(visitor: Visitor<T, R>, fallback: (T) -> R): R? = null

    fun <K, V> index(key: K, value: V): Map<K, V> where K : Comparable<K>, V : Entity = mapOf(key to value)

    fun add(value: T) {}

    fun add(value: T, position: Int) {}

    operator fun plus(other: Tree<T>): Tree<T> = other
}

sealed class Shape {
    object Empty : Shape()

    class Group : Shape(), Entity {
        override val id: String = "group"
        val members: List<Shape> = listOf()
    }
}

enum class Planet : Entity {
    EARTH {
        override fun gravity(): Double = 9.8
    },
    MARS {
        override fun gravity(): Double = 3.7
    };

    override val id: String = "planet"

    abstract fun gravity(): Double
}

class Leaf : Tree<String>(), Tree.Listener {
    override fun changed(tree: Tree<*>) {}

    companion object Factory {
        fun create(): Leaf = Leaf()
    }
}

fun <T : Comparable<T>> Tree<T>.depth(): Int = 0

inline fun <reified T> List<*>.firstOf(): T? = null
