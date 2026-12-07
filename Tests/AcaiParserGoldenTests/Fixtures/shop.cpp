#include <memory>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

namespace shop {

enum class Category {
    Food,
    Tool
};

struct Money {
    double amount;
    std::string currency;
};

using Price = Money;

template <typename T>
using Boxed = std::vector<T>;

class Logger {
public:
    using Sink = Money;

    void log(const std::string &message);
    Logger *clone() const;
};

class Priced {
public:
    virtual double price() const = 0;
    virtual ~Priced() = default;
};

class Item : public Priced {
protected:
    std::string name;

public:
    explicit Item(const std::string &name);
    virtual std::string describe() const;
};

class Product : public Item {
private:
    Logger audit;
    double base;
    std::vector<std::string> tags;

public:
    double discount;
    static const std::string defaultCurrency;
    std::unique_ptr<Money> owned;
    std::shared_ptr<Logger> sharedAudit;
    std::weak_ptr<Logger> observer;
    std::pair<int, Money> pricing;
    Logger *external;
    char shortCode[4];

    class Builder {
    public:
        Product build() const {
            return Product("", 0.0);
        }
    };

    Product(const std::string &name, double base);

    double price() const override {
        return base - discount;
    }

    std::string describe() const override {
        return name;
    }

    Category classify(int value) {
        Logger local;
        local.log("classify");
        if (value > 10) {
            return Category::Tool;
        } else if (value > 5) {
            return Category::Food;
        }
        for (int index = 0; index < value; ++index) {
            discount += index;
        }
        return Category::Food;
    }

    template <typename T>
    T identity(T value) const {
        return value;
    }
};

double topLevelDiscount(const Product &product) {
    return product.price();
}

}  // namespace shop
