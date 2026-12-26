// Emit fixed-width octal escapes so every byte is independent of its neighbours
// and the compiler's source encoding. The literal adds a trailing zero.
#include <fstream>
#include <iostream>
#include <string>

int main(int argc, char** argv) {
    if (argc < 6 || argc % 2 != 0)
        return 1;
    std::ofstream out(argv[1], std::ios::binary);
    out << "#include \"" << argv[2] << "\"\nnamespace " << argv[3] << " {\n";
    for (int i = 4; i < argc; i += 2) {
        const auto storage = "bytes" + std::to_string(i / 2);
        std::ifstream in(argv[i + 1], std::ios::binary);
        out << "static constexpr unsigned char " << storage << "[] =\n\"\"\n";
        char buffer[64];
        while (in.read(buffer, sizeof buffer) || in.gcount()) {
            out << '"';
            for (int j = 0; j < in.gcount(); ++j) {
                const auto b = static_cast<unsigned char>(buffer[j]);
                out << '\\' << (b >> 6) << ((b >> 3) & 7) << (b & 7);
            }
            out << "\"\n";
        }
        if (!in.eof() || in.bad()) {
            std::cerr << "Cannot read asset " << argv[i + 1] << '\n';
            return 1;
        }
        out << ";\nconst unsigned char* const " << argv[i] << " = " << storage << ";\n"
            << "const std::size_t " << argv[i] << "Size = sizeof(" << storage << ") - 1;\n";
    }
    out << "}\n";
    out.close();
    return out ? 0 : 1;
}
