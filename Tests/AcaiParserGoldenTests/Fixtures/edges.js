const kind = Symbol("kind");

class Tree {
    static Builder = class {
        depth = 0;

        build() {
            return new Tree();
        }
    };

    static {
        Tree.count = 0;
    }

    children = new Map();

    [kind]() {
        return "tree";
    }

    "quoted name"() {
        return 1;
    }

    *walk() {
        yield* this.children.values();
    }

    async *stream(...sources) {
        for await (const source of sources) {
            yield source;
        }
    }

    add(value, { position = 0, ...rest } = {}, [first, second] = []) {
        const attach = function (node) {
            return node;
        };
        return attach(value);
    }
}

const Leaf = class extends Tree {
    add(value) {
        return super.add(value);
    }
};

const Named = class NamedTree extends Tree {
    label = "named";
};

const Serializable = (Base) =>
    class extends Base {
        serialize() {
            return JSON.stringify(this);
        }
    };

class Document extends Serializable(Tree) {
    title = "untitled";
}

function outer() {
    class Local {
        depth() {
            return 1;
        }
    }

    function inner() {
        return new Local().depth();
    }

    return inner();
}

const registry = {
    tree: new Tree(),
    lookup(name) {
        return this.tree;
    },
};

export default class extends Leaf {
    anonymous = true;
}

export { Tree, Leaf as Twig, Named, Document, outer, registry };
