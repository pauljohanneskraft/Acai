#include <stddef.h>
#include <stdint.h>

typedef unsigned long Size;
typedef struct Node Node;
typedef int (*Compare)(const void *left, const void *right);
typedef Node *NodeRef;

struct Node {
    Node *next;
    struct {
        int row;
        int column;
    } position;
    struct Payload {
        Size size;
        union {
            int64_t integer;
            double real;
        } value;
    } payload;
    Compare compare;
    int class;
    int template[2][3];
};

union Number {
    int integer;
    float real;
};

enum Flags {
    FLAG_NONE = 0,
    FLAG_BOLD = 1 << 0,
    FLAG_ALL = FLAG_BOLD | 0x10
};

typedef struct Tree {
    NodeRef root;
    enum Flags flags;
    void (*visit)(struct Tree *tree, void (*callback)(Node *node));
} Tree;

typedef enum Direction { DIRECTION_UP, DIRECTION_DOWN } Direction;

#if defined(TREE_DEBUG)
static int debug_level = 2;
#else
static int debug_level = 0;
#endif

static const Node *const roots[4];

Compare tree_order(Tree *tree) {
    return tree->root->compare;
}

int (*tree_picker(Direction direction))(const void *, const void *) {
    return direction == DIRECTION_UP ? NULL : NULL;
}

static inline Size tree_size(const Tree *restrict tree, Node nodes[], Node **out) {
    Node *new = tree->root;
    *out = new->next;
    return (Size)new->payload.size + sizeof(union Number);
}
