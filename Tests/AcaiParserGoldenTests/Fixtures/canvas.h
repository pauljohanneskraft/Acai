#ifndef CANVAS_H
#define CANVAS_H

#include <memory>
#include <string>
#include <vector>

namespace canvas {

class Shape {
public:
    virtual ~Shape() = default;
    virtual double area() const = 0;
};

template <typename T>
class Layer {
public:
    explicit Layer(std::string name);
    void add(std::unique_ptr<T> item);
    std::size_t count() const { return items.size(); }

private:
    std::string name;
    std::vector<std::unique_ptr<T>> items;
};

class Canvas {
public:
    Layer<Shape> &layer(int index);
    double area() const;

private:
    std::vector<Layer<Shape>> layers;
};

}  // namespace canvas

#endif
