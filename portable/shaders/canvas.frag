#version 440
layout(location = 0) in vec4 fill;
layout(location = 0) out vec4 pixel;
void main() {
    pixel = fill;
}
