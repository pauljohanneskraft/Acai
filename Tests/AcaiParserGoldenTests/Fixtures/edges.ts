import type { Remote } from "./remote";

export type Index<T> = Record<string, Array<Tree<T>>>;
export type Id = string | number;
export type Shape = { kind: "circle"; radius: number } | { kind: "square"; side: number };
export type Partialised<T> = { [K in keyof T]?: T[K] };
export type Unwrapped<T> = T extends Promise<infer U> ? U : never;

export interface Entity<K extends Id = string> {
    readonly id: K;
    label?: string;
    [key: string]: unknown;
}

export interface Visitor<T, R> extends Entity, Iterable<T> {
    (value: T): R;
    new (value: T): Visitor<T, R>;
    visit(value: T): R;
    readonly fallback: (value: T) => R;
}

export const enum Direction {
    Up = 1,
    Down,
}

export class Tree<T, K extends keyof T = keyof T> implements Entity {
    [key: string]: unknown;
    id: string = <string>"tree";
    children: Map<string, Array<Tree<T>>> = new Map();
    pair: [left: T, right?: T] | null = null;
    pick: T[K] | undefined;
    remote: Remote.Handle<T> | undefined;

    add(value: T): void;
    add(value: T, position: number): void;
    add(value: T, position?: number): void {}

    map<R extends object>(change: (value: T) => R): Tree<R> {
        return new Tree<R>();
    }

    isLeaf(this: Tree<T>, other: unknown): other is Tree<T> {
        return other instanceof Tree;
    }

    static Builder = class {
        depth = 0;
    };
}

export namespace Graph {
    export interface Edge {
        from: Entity;
        to: Entity;
    }

    export namespace Layout {
        export class Grid extends Tree<Edge> {
            columns: number = 1;
        }
    }

    export function connect(from: Entity, to: Entity): Edge {
        return { from, to };
    }
}

declare module "remote" {
    export interface Handle {
        url: string;
    }
}

export abstract class Mixed extends Graph.Layout.Grid implements Visitor<string, number>, Entity {
    abstract visit(value: string): number;
}

export default class {
    anonymous: boolean = true;
}
