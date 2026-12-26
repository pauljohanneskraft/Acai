package com.example.graph;

import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

@interface Tracked {
    String value() default "";
}

interface Visitor<R> {
    R visit(Tree<?> tree);

    default R visitAll(List<? extends Tree<?>> trees) {
        return visit(trees.get(0));
    }
}

class Tree<T extends Comparable<T>> {
    T value;
    Map<String, List<Tree<T>>> children;
    Map.Entry<String, T> pinned;

    static class Builder<T extends Comparable<T>> {
        Tree<T> root;

        class Cursor {
            int depth;

            enum Direction {
                UP,
                DOWN
            }

            Direction direction() {
                return Direction.UP;
            }
        }

        Tree<T> build() {
            return root;
        }
    }

    interface Listener {
        void changed(Tree<?> tree);
    }

    <R> R accept(Visitor<? super R> visitor, Function<T, ? extends R> fallback) {
        return fallback.apply(value);
    }

    <K extends Comparable<K> & Runnable, V> Map<K, V> index(K key, V value) {
        return Map.of(key, value);
    }

    void add(T value) {
    }

    void add(T value, int position) {
    }

    Comparator<T> ordering() {
        return new Comparator<T>() {
            @Override
            public int compare(T left, T right) {
                return left.compareTo(right);
            }
        };
    }
}

@Tracked("leaf")
final class Leaf extends Tree<String> implements Comparable<Leaf>, Tree.Listener {
    public int compareTo(Leaf other) {
        return 0;
    }

    public void changed(Tree<?> tree) {
    }
}

sealed interface Shape permits Circle, Square {
}

record Circle(double radius) implements Shape {
}

record Square(double side) implements Shape {
    static Square unit() {
        return new Square(1.0);
    }
}
