#include <functional>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace graph::model {

template <typename T, int Capacity = 8>
class Tree {
public:
    class Builder {
    public:
        struct Cursor {
            enum Direction : unsigned { Up = 1, Down };
            int depth;
            Direction direction;
        };

        Cursor cursor;
        Tree<T, Capacity> build() const;
    };

    union Slot {
        int integer;
        double real;
    };

    std::map<std::string, std::vector<std::unique_ptr<Tree<T>>>> children;
    std::function<void(const T &)> visit;
    T values[Capacity];
    int (*compare)(const T &, const T &);

    void add(const T &value);
    void add(T &&value, int position);

    template <typename R>
    Tree<R> map(std::function<R(T)> change) const;

    bool operator==(const Tree &other) const { return true; }
    operator bool() const { return true; }
};

template <typename T, int Capacity>
void Tree<T, Capacity>::add(const T &value) {
    values[0] = value;
}

template <>
class Tree<bool, 1> {
public:
    bool only;
};

namespace {
struct Hidden {
    int depth;
};
}

struct Shape {
    virtual ~Shape() = default;
    virtual double area() const = 0;
};

struct Named {
    std::string name;
};

class Circle final : public virtual Shape, private Named {
    double radius = 1.0;

public:
    double area() const override { return radius; }
};

class Leaf : public Tree<std::string>, protected graph::model::Named {
    using Tree<std::string>::add;
};

}  // namespace graph::model

typedef graph::model::Circle Round;

template <typename... Shapes>
int count(const Shapes &...shapes) {
    return sizeof...(shapes);
}

auto unit() -> graph::model::Circle {
    return graph::model::Circle();
}
