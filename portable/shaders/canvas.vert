#version 440
layout(location = 0) in vec2 point;
layout(location = 1) in vec4 color;
layout(location = 0) out vec4 fill;
void main() {
    gl_Position = vec4(point, 0.0, 1.0);
    fill = color;
}
